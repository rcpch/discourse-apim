# frozen_string_literal: true

module DiscourseApim
  # Every organisation with a key that's used your APIs in the last year: what for, how much,
  # whether they pay, how close they've come to their limit and what to do next. Leaves out your
  # own keys.
  class CustomerHealth
    DAYS = 365
    # As well as this one so far
    FULL_MONTHS = 12

    Line =
      Struct.new(
        :id,
        :name,
        :contact,
        :purposes,
        :arrangement,
        :plan_agreed,
        :keys,
        :calls,
        :previous_calls,
        :months,
        :limit,
        :steps,
        :hidden_until,
        :note,
        keyword_init: true,
      ) do
        alias_method :read_attribute_for_serialization, :public_send

        def agreed
          arrangement || plan_agreed || "unknown"
        end
      end

    alias read_attribute_for_serialization public_send

    def initialize(guardian, now: Time.now.utc)
      @guardian = guardian
      @now = now.utc
    end

    # Set if there's less than a year of figures
    def known_from
      Sync.known_from&.to_date if !Sync.known?(first_day)
    end

    # How many are on the list of who to contact
    def to_contact
      follow_ups.to_contact.size
    end

    # The start of the time that limits are for
    def limits_from
      demand.first_month.to_date
    end

    def months
      @months ||= (0..FULL_MONTHS).map { |n| (first_month + n.months).to_date }
    end

    # How many have a key, but haven't used it
    def unused
      by_organisation.count { |_, keys| keys.any?(&:active?) } - in_use.size
    end

    # Most calls first
    def organisations
      return [] if !Sync.last_synced_at

      @organisations ||=
        in_use.map { |name, keys| describe(name, keys) }.sort_by { |line| -line.calls }
    end

    def csv_rows
      so_far = I18n.t("discourse_apim.so_far", period: month_name(months.last))
      headings = ->(names) { names.map { |name| I18n.t("discourse_apim.csv.#{name}") } }

      organisations
        .map { |line| csv_row(line) }
        .unshift(
          [
            *headings.call(%w[organisation contact purpose agreed plan year year_before]),
            *months[...-1].map { |month| month_name(month) },
            so_far,
            *headings.call(%w[limit most_used next_steps reasons note]),
          ],
        )
    end

    private

    def csv_row(line)
      [
        line.name,
        line.contact,
        line.purposes.join("\n"),
        I18n.t("discourse_apim.agreed.#{line.agreed}"),
        line.keys.map(&:name).uniq.join("\n"),
        line.calls,
        line.previous_calls,
        *line.months,
        line.limit&.limit,
        line.limit&.used,
        line.steps.pluck(:title).join("\n"),
        line.steps.pluck(:reasons).flatten.join("\n"),
        line.note&.text,
      ]
    end

    def describe(name, keys)
      working = working(keys)
      organisation = Organisation.new(name, working | keys, domains)
      titles = organisation.titles(working)
      agreed = organisation.agreed_key

      Line.new(
        id: organisation.busiest.id,
        name: name,
        contact: organisation.contact,
        purposes: working.filter_map(&:purpose).uniq,
        arrangement: agreed.arrangement,
        plan_agreed: agreed.plan&.agreed,
        keys: working.map { |key| rows[key.id].with_title(titles[key.id]) },
        calls: total(year, keys),
        previous_calls: year_before && total(year_before, keys),
        months: monthly(keys),
        limit: limit(working),
        steps: next_steps.for(working, agreed: agreed.agreed, titles: titles),
        hidden_until:
          working.filter_map { |key| key.follow_up_after if follow_ups.hidden?(key) }.max,
        note: latest_note(working),
      )
    end

    def latest_note(keys)
      notes.values_at(*keys.map(&:id)).compact.max_by(&:id)
    end

    # Leaves out any they haven't used, unless they've only used ones that no longer work
    def working(keys)
      working = keys.select(&:active?)
      used = working.select { |key| used?(key) }
      (used.presence || working).sort_by { |key| [-rows[key.id].calls, -year[key.id].to_i] }
    end

    # Whichever came closest. nil if there isn't one for the key they use most, as that's the
    # one that matters.
    def limit(keys)
      peaks = demand.peaks.values_at(*keys)
      peaks.compact.max_by { |peak| peak.used.fdiv(peak.limit) } if peaks.first
    end

    def in_use
      @in_use ||=
        by_organisation.select { |_, keys| keys.any?(&:active?) && keys.any? { |key| used?(key) } }
    end

    def by_organisation
      @by_organisation ||=
        begin
          keys =
            Key
              .includes(:plan, :api, :group, :idle_check, :plan_request, user: :primary_email)
              .reject { |key| key.agreed == "ours" }
          Organisations.new(domains).group(keys.sort_by { |key| -year[key.id].to_i })
        end
    end

    def used?(key)
      year.key?(key.id)
    end

    # What the dashboard knows about each key, for the window that opens from it
    def rows
      @rows ||= CustomerKey.for(in_use.flat_map(&:last), @guardian).index_by(&:id)
    end

    def first_day
      @now.beginning_of_day - (DAYS - 1).days
    end

    def first_month
      @now.beginning_of_month - FULL_MONTHS.months
    end

    # { key id => successful calls }, for each that's been used, even if none of them worked
    def year
      @year ||= Usage.daily.where(starts_at: first_day..).group(:key_id).sum(:success)
    end

    # nil if Azure's figures don't go back that far
    def year_before
      return @year_before if defined?(@year_before)

      from = first_day - DAYS.days
      @year_before =
        (Usage.daily.between(from, first_day).group(:key_id).sum(:success) if Sync.known?(from))
    end

    def total(calls, keys)
      keys.sum { |key| calls[key.id].to_i }
    end

    # Successful calls in each month. nil for any before Azure's figures start.
    def monthly(keys)
      months.map do |month|
        keys.sum { |key| by_month[[key.id, month]].to_i } if known_months.include?(month)
      end
    end

    def by_month
      @by_month ||= Usage.daily.where(starts_at: first_month..).successful_by_month
    end

    def known_months
      @known_months ||= months.select { |month| Sync.known?(month.end_of_month.end_of_day) }
    end

    def notes
      @notes ||= Note.written.latest_for(rows.keys)
    end

    def domains
      @domains ||= EmailDomains.new
    end

    def follow_ups
      @follow_ups ||= FollowUps.new(@guardian, now: @now)
    end

    def demand
      @demand ||= Demand.new(by_organisation.flat_map(&:last), now: @now)
    end

    def next_steps
      @next_steps ||= NextSteps.new(follow_ups, rows, now: @now)
    end

    def month_name(month)
      I18n.l(month, format: "%B %Y")
    end
  end
end
