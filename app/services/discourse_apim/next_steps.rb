# frozen_string_literal: true

module DiscourseApim
  # What your team could do next about each organisation, and why
  class NextSteps
    include ActiveSupport::NumberHelper

    # Most useful first. All but the last four come from the list of who to contact.
    KINDS = [*FollowUps::REASONS, "quiet", "unanswered", "stopped", "rejected"]

    # rows are what the dashboard says about each key, by ID
    def initialize(follow_ups, rows, now: Time.now.utc)
      @follow_ups = follow_ups
      @rows = rows
      @from = now.utc.beginning_of_day - (Health::DAYS - 1).days
    end

    # [{ kind, title, reasons }] for one organisation's working keys. titles say which is which,
    # by ID, if it has several. Leaves out any your team has taken off the list of who to
    # contact, as they'll have dealt with those.
    def for(keys, agreed:, titles: {})
      current = keys.reject { |key| @follow_ups.hidden?(key) }
      return [] if current.empty?

      found = about_each(current, titles) { |key| contact(key) }
      if keys.any? { |key| @rows[key.id][:calls] > 0 }
        found << unrecorded(keys) if found.empty? && !agreed
        found.concat(about_each(current, titles) { |key| quiet(key) })
      elsif agreed != "free"
        # People often try something for free and find they don't need it
        found << stopped(keys)
      end
      found.concat(about_each(current, titles) { |key| unanswered(key) })
      found << rejected(current)

      found
        .compact
        .group_by(&:first)
        .sort_by { |kind, _| KINDS.index(kind) }
        .map { |kind, reasons| { kind:, title: t("#{kind}.title"), reasons: reasons.map(&:last) } }
    end

    private

    # [[kind, reason]], for each key there's something to say about
    def about_each(keys, titles)
      keys.filter_map do |key|
        kind, reason = yield(key)
        [kind, [titles[key.id], reason].compact.join(": ")] if kind
      end
    end

    # If there are several reasons, dealing with the first will probably cover the rest
    def contact(key)
      reason = reasons_to_contact[key]&.first
      return if !reason

      about = [@follow_ups.describe(reason), @follow_ups.suggestion(key, [reason])]
      [reason.kind, about.compact.join(" ")]
    end

    def reasons_to_contact
      @reasons_to_contact ||= [*@follow_ups.to_contact, *@follow_ups.unrecorded].to_h
    end

    # The list of who to contact only has the ones that nothing limits
    def unrecorded(keys)
      calls = keys.sum { |key| counts(key).first }
      return if calls.zero?
      ["unrecorded", t("unrecorded.reason", count: calls, calls: number_to_delimited(calls))]
    end

    def quiet(key)
      row = @rows[key.id]
      return if row[:status] != "gone_quiet"

      ["quiet", t("quiet.reason", date: date_of(Time.zone.parse(row[:problem]["since"])))]
    end

    # Your team's asked whether they still need it, and it's for your team to decide now
    def unanswered(key)
      check = key.idle_check
      return if !check&.overdue?

      due = TimeWindows.describe(check.due_on)
      ["unanswered", t("unanswered.reason", date: date_of(check.created_at), due:)]
    end

    # Unless they've been asked, whether or not they've answered
    def stopped(keys)
      last = keys.filter_map(&:last_called_at).max
      return if !last || keys.any? { |key| key.idle_check&.recent? }

      ["stopped", t("stopped.reason", date: TimeWindows.describe(last.to_date))]
    end

    def rejected(keys)
      successful, rejected = keys.map { |key| counts(key) }.transpose.map(&:sum)
      calls = successful + rejected
      return if !Health.failing?(calls, rejected)

      cause = most_common_cause(keys)
      sentences = [
        t("rejected.reason", percent: (rejected * 100.0 / calls).round),
        (t("rejected.cause", cause: cause) if cause),
      ]
      ["rejected", sentences.compact.join(" ")]
    end

    # How many calls worked and how many were rejected. Reaching a limit has its own step.
    def counts(key)
      success, blocked, failed, other = recent_calls[key.id] || [0, 0, 0, 0]
      [success, failed + other + (key.plan&.quota_calls ? 0 : blocked)]
    end

    # { key id => calls of each kind }
    def recent_calls
      @recent_calls ||=
        Usage
          .daily
          .where(starts_at: @from..)
          .group(:key_id)
          .pluck(:key_id, *Usage::KINDS.map { |kind| Arel.sql("SUM(#{kind})::bigint") })
          .to_h { |id, *counts| [id, counts] }
    end

    # nil if we don't know, as Azure's reports don't say
    def most_common_cause(keys)
      totals =
        keys.filter_map { |key| causes[key.id] }.reduce { |a, b| a.merge(b) { |_, x, y| x + y } }
      cause, = totals&.max_by(&:last)
      I18n.t("discourse_apim.causes.#{cause}.title") if cause
    end

    # { key id => { cause => calls } }, for the ones that count as rejected here
    def causes
      @causes ||=
        CallError
          .where(starts_at: @from..)
          .group(:key_id, :code, :reason)
          .sum(:calls)
          .each_with_object({}) do |((id, code, reason), calls), found|
            cause = CallError.cause(code, reason)
            next if %w[hung_up limit].include?(cause)
            (found[id] ||= Hash.new(0))[cause] += calls
          end
    end

    def date_of(time)
      TimeWindows.describe(time.in_time_zone(TimeWindows.zone).to_date)
    end

    def t(name, facts = {})
      I18n.t("discourse_apim.next_steps.#{name}", **facts)
    end
  end
end
