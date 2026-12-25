# frozen_string_literal: true

module DiscourseApim
  # Customers your team might want to talk to, and why. Azure doesn't record who's paying, so
  # this goes by what's been agreed here, and leaves out keys that are your own.
  class FollowUps
    include ActiveSupport::NumberHelper

    # The surest first. The last isn't a reason to contact them, but to find out what they've
    # agreed to.
    REASONS = %w[asked not_replaced blocked over_guide off_plan repeat busier unrecorded]

    # Compared with each of the 8 weeks up to 4 weeks ago. Leaving out the ones since then
    # keeps someone who's just gone live on the list for about a month, for your team to notice.
    # Replaying nine months of a real service's calls, this picked out five customers.
    BUSIER_THAN = 4...12
    BUSIER_TIMES = 3
    BUSIER_LEAST = 500

    # sentences are which wording to use, filled in with the facts. needs is how many calls a
    # month would suit them, if we can tell. others are any more keys it's about.
    Reason = Struct.new(:kind, :key, :others, :size, :needs, :sentences, :facts, keyword_init: true)

    def initialize(guardian, now: Time.now.utc)
      @guardian = guardian
      @now = now.utc
    end

    def as_json(*)
      {
        ready: Sync.last_synced_at.present?,
        synced_at: Sync.last_synced_at,
        can_manage: @guardian.can_manage_apim?,
        api_problems: ApiHealth.problem_count,
        agreed: calls_by_agreement,
        # We can't suggest these, as we don't know how much they allow
        plans_without_limits: Plan.for_customers.count { |plan| !plan.monthly_calls },
        customers: present(to_contact),
        unrecorded: present(unrecorded),
        hidden: present(hidden),
      }
    end

    # [[key, reasons]], with whoever matters most first
    def to_contact
      lists[:to_contact] || []
    end

    # Ones that would be over the smallest limit, if anybody had said they had one
    def unrecorded
      lists[:unrecorded] || []
    end

    # The ones your team has taken off the list for now
    def hidden
      lists[:hidden] || []
    end

    # Successful calls in the last 30 days, by what's been agreed about paying
    def calls_by_agreement
      groups = keys.group_by { |key| key.agreed || "unknown" }

      [*Key::ARRANGEMENTS, "unknown"].map do |arrangement|
        used = (groups[arrangement] || []).select { |key| calls[key.id].to_i > 0 }
        { id: arrangement, keys: used.size, calls: used.sum { |key| calls[key.id] } }
      end
    end

    def describe(reason)
      Joining.sentences(*reason.sentences.compact.map { |name| t(name, **reason.facts) })
    end

    # Which plan would be enough for all of these reasons, if there is one
    def suggestion(key, reasons)
      plan = plan_for(key, most_needed(reasons))
      t("suggest", plan: plan.name, limit: number(plan.monthly_calls)) if plan
    end

    # Unless they've asked for something since
    def hidden?(key)
      key.follow_up_after.present? && key.follow_up_after > TimeWindows.today && !key.plan_request
    end

    private

    def lists
      @lists ||=
        reasons_by_key.group_by do |key, reasons|
          next :hidden if hidden?(key)
          reasons.first.kind == "unrecorded" ? :unrecorded : :to_contact
        end
    end

    def present(entries)
      found = entries.map(&:first)
      others = entries.to_h { |key, reasons| [key, reasons.flat_map { |r| r.others || [] }] }
      rows =
        Dashboard.new(@guardian).rows_for(found + others.values.flatten).index_by { |r| r[:id] }
      notes = Note.written.latest_for(found)
      messages = Note.of_messages.latest_for(found)

      entries.map do |key, reasons|
        {
          key: rows[key.id],
          others: others[key].map { |other| rows[other.id] },
          kind: reasons.first.kind,
          reasons: reasons.map { |reason| describe(reason) },
          suggestion: suggestion(key, reasons),
          draft: draft(key, reasons.first, most_needed(reasons)),
          can_message: key.owner.present? && @guardian.can_send_private_message?(key.owner),
          email: domains.contact_for(key),
          hidden_until: (key.follow_up_after if hidden?(key)),
          note: present_note(notes[key.id]),
          message: present_note(messages[key.id]),
        }
      end
    end

    def present_note(note)
      NoteSerializer.new(note, scope: @guardian, root: false).as_json if note
    end

    def most_needed(reasons)
      reasons.filter_map(&:needs).max
    end

    # What someone could send them, to change first if they like. nil if your team needs to
    # find out what's been agreed before anyone gets in touch.
    def draft(key, reason, needs)
      return if reason.kind == "unrecorded"

      facts = { **reason.facts, offer: offer(key, needs) }

      {
        title: t("draft.#{reason.kind}.title", **facts),
        body: t("draft.#{reason.kind}.body", **facts),
      }
    end

    def offer(key, needs)
      return t("draft.offer_any") if !needs

      plan = plan_for(key, needs)
      facts = { needs: roughly(needs) }
      return t("draft.offer", facts) if !plan

      t("draft.offer_plan", { **facts, plan: plan.name, limit: number(plan.monthly_calls) })
    end

    def plan_for(key, needs)
      demand.plan_for(key, needs) if needs
    end

    def keys
      @keys ||=
        Key.includes(:plan, :api, :user, :group, :open_notices, plan_request: :created_by).to_a
    end

    # The ones that customers are using
    def theirs
      @theirs ||= keys.select { |key| key.active? && key.agreed != "ours" }
    end

    def plans
      @plans ||= Plan.all.to_a
    end

    def every_api
      @every_api ||= Api.pluck(:azure_id)
    end

    def demand
      @demand ||= Demand.new(theirs, now: @now)
    end

    def reasons_by_key
      return [] if !Sync.last_synced_at

      @reasons_by_key ||=
        begin
          found = [asked, not_replaced, blocked, over_guide, off_plan, repeat, busier]
          found = found.flatten.group_by(&:key)
          unrecorded_limits.each { |reason| found[reason.key] ||= [reason] }
          found.sort_by { |_, (reason)| [REASONS.index(reason.kind), -reason.size] }
        end
    end

    # Whoever's been waiting longest first
    def asked
      theirs
        .select(&:plan_request)
        .map do |key|
          request = key.plan_request

          Reason.new(
            kind: "asked",
            key: key,
            size: @now - request.created_at,
            sentences: ["asked"],
            facts: {
              username: request.created_by.username,
              plan: request.plan,
              date: date(request.created_at.in_time_zone(TimeWindows.zone).to_date),
            },
          )
        end
    end

    # Your team asked them to by a date, which has gone. Whoever's had longest comes first.
    def not_replaced
      theirs
        .select { |key| key.notice&.overdue? }
        .map do |key|
          due_on = key.notice.due_on

          Reason.new(
            kind: "not_replaced",
            key: key,
            size: (TimeWindows.today - due_on).to_i,
            sentences: ["not_replaced", ("not_replaced_yet" if key.replacing_since)],
            facts: {
              date: date(key.notice.created_at.in_time_zone(TimeWindows.zone).to_date),
              due: date(due_on),
            },
          )
        end
    end

    def blocked
      demand.blocked.filter_map do |key, blocked|
        next if enough_elsewhere?(key, blocked.needs)

        Reason.new(
          kind: "blocked",
          key: key,
          size: blocked.calls,
          needs: blocked.needs,
          sentences: ["blocked"],
          facts: {
            count: blocked.calls,
            calls: number(blocked.calls),
            days: t("days", count: blocked.days),
            date: date(blocked.last_on),
            needs: roughly(blocked.needs),
          },
        )
      end
    end

    # People who've been given a bigger key often still use their first one for testing
    def enough_elsewhere?(key, needs)
      theirs.any? do |other|
        next if other == key || calls[other.id].to_i.zero? || !lookalikes.same_person?(key, other)

        limit = other.monthly_calls
        (!limit || limit >= needs) && (key.api_ids(every_api) - other.api_ids(every_api)).empty?
      end
    end

    def over_guide
      demand.over.map do |key, over|
        Reason.new(
          kind: "over_guide",
          key: key,
          size: over.calls.to_f / over.limit,
          needs: over.needs,
          sentences: ["over_guide", ("over_guide_months" if over.months > 1)],
          facts: {
            calls: number(over.calls),
            month: I18n.l(over.month, format: "%B"),
            limit: number(over.limit),
            months: over.months,
            of_months: Demand::MONTHS,
          },
        )
      end
    end

    def repeat
      lookalikes.customers.map do |customer|
        # Whichever they've been taken off the list by, as another could be busier now
        key = customer.keys.find { |k| hidden?(k) } || customer.keys.first
        others = customer.keys - [key]
        later, earlier, days = customer.made_after

        Reason.new(
          kind: "repeat",
          key: key,
          others: others,
          size: customer.calls,
          sentences: [
            "repeat",
            *signs(customer),
            ("repeat_after#{"_same_day" if days.zero?}" if later),
          ],
          facts: {
            others: others.map(&:customer).to_sentence,
            calls: number(customer.calls),
            period: t("days", count: (customer.plan.quota_seconds / 1.day.to_f).round),
            date: date(customer.until),
            limit: number(customer.plan.quota_calls),
            plan: customer.plan.name,
            domain: customer.domain,
            percent: customer.share && (customer.share * 100).floor,
            later: later&.customer,
            earlier: earlier&.customer,
            days: t("days", count: days.to_i),
          },
        )
      end
    end

    # Why we think they're one customer, with only the strongest of the ones about who they are
    def signs(customer)
      who = %w[owner email domain name].find { |sign| customer[sign] }
      found = [who && "repeat_#{who}", customer.share && "repeat_places"].compact
      found.presence || ["repeat_mixed"]
    end

    # Taken off the plan it was made for, so that plan's limit doesn't apply any more
    def off_plan
      without_limit
        .filter_map do |key|
          plan = Lookalikes.made_for(key, plans) if !key.plan_azure_id
          [key, plan] if plan && calls[key.id] > plan.monthly_calls.to_i
        end
        .map do |key, plan|
          limit = plan.monthly_calls

          Reason.new(
            kind: "off_plan",
            key: key,
            size: calls[key.id],
            needs: calls[key.id],
            sentences: ["used", limit ? "off_plan_limit" : "off_plan"],
            facts: {
              calls: number(calls[key.id]),
              plan: plan.name,
              limit: number(limit),
            },
          )
        end
    end

    def unrecorded_limits
      without_limit.map do |key|
        Reason.new(
          kind: "unrecorded",
          key: key,
          size: calls[key.id],
          needs: calls[key.id],
          sentences: ["used", ("unlimited_plan" if key.plan)],
          facts: {
            calls: number(calls[key.id]),
            plan: key.plan&.name,
          },
        )
      end
    end

    # Keys with no limit or guide, where nobody's said what they've agreed to. That's only a
    # question for services that do limit people, and for more calls than the smallest limit.
    def without_limit
      least = plans.filter_map(&:monthly_calls).min
      return [] if !least

      @without_limit ||=
        theirs.select do |key|
          !key.agreed && !key.monthly_calls && !key.plan&.quota_calls && calls[key.id].to_i > least
        end
    end

    # In the last 7 whole days, which are week 0
    def busier
      today = @now.beginning_of_day
      from = today - BUSIER_THAN.end.weeks
      return [] if !Sync.known?(from)

      week = Arel.sql("('#{today.to_date.iso8601}'::date - starts_at::date - 1) / 7")
      weeks = Usage.daily.between(from, today).group(:key_id, week).calls_by_group

      theirs.filter_map do |key|
        # Nobody knows what's usual for a new one
        next if key.azure_created_at&.after?(today - BUSIER_THAN.size.weeks)

        latest = weeks[[key.id, 0]].to_i
        most = BUSIER_THAN.map { |n| weeks[[key.id, n]].to_i }.max
        next if latest < most * BUSIER_TIMES || latest - most < BUSIER_LEAST

        Reason.new(
          kind: "busier",
          key: key,
          size: latest,
          sentences: [most.zero? ? "busier_new" : "busier"],
          facts: {
            calls: number(latest),
            most: number(most),
            weeks: BUSIER_THAN.size,
            date: date(today.to_date - (BUSIER_THAN.begin * 7) - 1),
          },
        )
      end
    end

    # { key id => successful calls in the last 30 days }
    def calls
      @calls ||=
        Usage
          .daily
          .where(starts_at: (@now.beginning_of_day - (Health::DAYS - 1).days)..)
          .group(:key_id)
          .sum(:success)
    end

    def domains
      @domains ||= EmailDomains.new
    end

    def lookalikes
      @lookalikes ||= Lookalikes.new(keys, now: @now, domains: domains)
    end

    # Two significant figures, rounded up, as it's only an estimate
    def roughly(calls)
      number(calls.ceil(2 - calls.digits.size))
    end

    def number(value)
      number_to_delimited(value)
    end

    def date(value)
      TimeWindows.describe(value)
    end

    def t(name, facts = {})
      I18n.t("discourse_apim.follow_up.#{name}", **facts)
    end
  end
end
