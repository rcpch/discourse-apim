# frozen_string_literal: true

module DiscourseApim
  # Every organisation with a key that's used your APIs in the last year: what for, how much,
  # whether they pay, how close they've come to their limit and what to do next. Leaves out your
  # own keys.
  class CustomerHealth
    DAYS = 365
    # As well as this one so far
    FULL_MONTHS = 12

    def initialize(guardian, now: Time.now.utc)
      @guardian = guardian
      @now = now.utc
    end

    def as_json(*)
      {
        ready: Sync.last_synced_at.present?,
        synced_at: Sync.last_synced_at,
        # Set if there's less than a year of figures
        known_from: (Sync.known_from&.to_date if !Sync.known?(first_day)),
        can_manage: @guardian.can_manage_apim?,
        to_contact: follow_ups.to_contact.size,
        limits_from: demand.first_month.to_date,
        months: months,
        organisations: organisations,
        unused: unused,
      }
    end

    # Most calls first
    def organisations
      return [] if !Sync.last_synced_at

      @organisations ||=
        in_use
          .map { |name, keys| describe(name, keys) }
          .sort_by { |organisation| -organisation[:calls] }
    end

    def csv_rows
      so_far = I18n.t("discourse_apim.csv.so_far", month: month_name(months.last))
      headings = ->(names) { names.map { |name| I18n.t("discourse_apim.csv.#{name}") } }

      organisations
        .map { |organisation| csv_row(organisation) }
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

    def csv_row(organisation)
      agreed = organisation[:arrangement] || organisation[:plan_agreed] || "unknown"
      limit = organisation[:limit]
      steps = organisation[:steps]

      [
        organisation[:name],
        organisation[:contact],
        organisation[:purposes].join("\n"),
        I18n.t("discourse_apim.agreed.#{agreed}"),
        organisation[:keys].pluck(:name).uniq.join("\n"),
        organisation[:calls],
        organisation[:previous_calls],
        *organisation[:months],
        limit&.limit,
        limit&.used,
        steps.pluck(:title).join("\n"),
        steps.pluck(:reasons).flatten.join("\n"),
        organisation[:note]&.text,
      ]
    end

    def describe(name, keys)
      working = working(keys)
      titles = titles(working)
      # Where there can only be one of something, it's from the key they use most now
      busiest = working.first
      agreed = keys.find { |key| key.active? && key.agreed == "paying" } || busiest

      {
        id: busiest.id,
        name: name,
        contact: (working | keys).filter_map { |key| domains.contact_for(key) }.first,
        purposes: working.filter_map(&:purpose).uniq,
        arrangement: agreed.arrangement,
        plan_agreed: agreed.plan&.agreed,
        keys: working.map { |key| rows[key.id].merge(title: titles[key.id]) },
        calls: total(year, keys),
        previous_calls: year_before && total(year_before, keys),
        months: monthly(keys),
        limit: limit(working),
        steps: next_steps.for(working, agreed: agreed.agreed, titles: titles),
        hidden_until:
          working.filter_map { |key| key.follow_up_after if follow_ups.hidden?(key) }.max,
        note: working.filter_map { |key| notes[key.id] }.max_by(&:id),
      }
    end

    # Leaves out any they haven't used, unless they've only used ones that no longer work
    def working(keys)
      working = keys.select(&:active?)
      used = working.select { |key| used?(key) }
      (used.presence || working).sort_by { |key| [-rows[key.id][:calls], -year[key.id].to_i] }
    end

    # What to call each key, by ID, if there are several
    def titles(keys)
      return {} if keys.one?

      same = keys.map(&:customer).tally
      keys.to_h do |key|
        [key.id, same[key.customer] > 1 ? "#{key.customer} (#{key.name})" : key.customer]
      end
    end

    # Whichever came closest. nil if there isn't one for the key they use most, as that's the
    # one that matters.
    def limit(keys)
      peaks = demand.peaks.values_at(*keys)
      peaks.compact.max_by { |peak| peak.used.fdiv(peak.limit) } if peaks.first
    end

    # How many have a key, but haven't used it
    def unused
      by_organisation.count { |_, keys| keys.any?(&:active?) } - in_use.size
    end

    def in_use
      @in_use ||=
        by_organisation.select { |_, keys| keys.any?(&:active?) && keys.any? { |key| used?(key) } }
    end

    def by_organisation
      @by_organisation ||=
        begin
          keys = Key.includes(:plan, :api, :user, :group).reject { |key| key.agreed == "ours" }
          Organisations.new(domains).group(keys.sort_by { |key| -year[key.id].to_i })
        end
    end

    def used?(key)
      year.key?(key.id)
    end

    # What the dashboard knows about each key, for the window that opens from it
    def rows
      @rows ||=
        Dashboard.new(@guardian).rows_for(in_use.flat_map(&:last)).index_by { |row| row[:id] }
    end

    def first_day
      @now.beginning_of_day - (DAYS - 1).days
    end

    def months
      @months ||= (0..FULL_MONTHS).map { |n| (first_month + n.months).to_date }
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
      month = Arel.sql("DATE_TRUNC('month', starts_at)::date")
      @by_month ||= Usage.daily.where(starts_at: first_month..).group(:key_id, month).sum(:success)
    end

    def known_months
      @known_months ||= months.select { |month| Sync.known?(month.end_of_month.end_of_day) }
    end

    # The latest about each key
    def notes
      @notes ||= Note.where(key_id: rows.keys).includes(:user).order(:id).index_by(&:key_id)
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
