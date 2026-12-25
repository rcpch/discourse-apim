# frozen_string_literal: true

module DiscourseApim
  # Successful calls by each organisation in one month or year, for sending invoices and seeing
  # who's come and gone. Leaves out your own keys.
  class UsageReport
    # Any less than this isn't worth comparing with the year before
    SHORTEST = 7

    Line =
      Struct.new(
        :id,
        :name,
        :contact,
        :agreed,
        :keys,
        :months,
        :calls,
        :previous_calls,
        :above_guide,
        :started_on,
        :stopped_on,
        keyword_init: true,
      ) { alias_method :read_attribute_for_serialization, :public_send }

    attr_reader :period

    alias read_attribute_for_serialization public_send

    def initialize(guardian, period)
      @guardian = guardian
      @period = period
    end

    def ready
      Sync.last_synced_at.present?
    end

    # Set if the figures start part of the way through
    def known_from
      first_known_day if first_known_day&.after?(period.starts_on)
    end

    # Most calls first
    def organisations
      @organisations ||= lines.select { |line| line.calls > 0 }.sort_by { |line| -line.calls }
    end

    def totals
      {
        calls: organisations.sum(&:calls),
        previous_calls: (lines.sum(&:previous_calls) if previous_calls),
        organisations: organisations.size,
        previous_organisations: (lines.count { |line| line.previous_calls > 0 } if previous_calls),
        above_guide: organisations.sum(&:above_guide),
        own_calls: ours.sum { |key| calls[key.id] },
        **started_and_stopped(period),
      }
    end

    # The same for each month there are figures for
    def monthly_totals
      months.each_with_index.filter_map do |month, index|
        next if !month.known?
        used = organisations.map { |line| line.months[index] }.select(&:positive?)

        {
          id: month.id,
          name: month.name,
          calls: used.sum,
          organisations: used.size,
          **started_and_stopped(month),
        }
      end
    end

    def months
      @months ||= period.months
    end

    def csv_rows
      organisations.map { |line| csv_row(line) }.unshift(csv_header)
    end

    private

    def csv_header
      total = %w[period_calls] if period.year?

      [
        *headings(%w[organisation contact agreed plan]),
        *period.known_months.map(&:name),
        *headings([*total, "same_time_before", "above_guide", "first_call", "stopped"]),
      ]
    end

    def headings(names)
      names.map { |name| I18n.t("discourse_apim.csv.#{name}") }
    end

    def csv_row(line)
      [
        line.name,
        line.contact,
        I18n.t("discourse_apim.agreed.#{line.agreed}"),
        line.keys.pluck(:name).uniq.join("\n"),
        *line.months.compact,
        *(line.calls if period.year?),
        line.previous_calls,
        line.above_guide,
        line.started_on,
        line.stopped_on,
      ]
    end

    # Includes any that only made calls the year before, to compare with
    def lines
      return [] if !ready

      @lines ||= by_organisation.filter_map { |name, keys| describe(name, keys) }
    end

    def describe(name, keys)
      organisation = Organisation.new(name, keys, domains)
      used = keys.select { |key| calls[key.id] > 0 }
      previous = previous_calls && keys.sum { |key| previous_calls[key.id].to_i }
      return if used.empty? && !previous&.positive?

      titles = organisation.titles(used)

      Line.new(
        id: organisation.busiest.id,
        name: name,
        contact: organisation.contact,
        agreed: organisation.agreed_key.agreed || "unknown",
        keys: used.map { |key| rows[key.id].merge(title: titles[key.id]) },
        months: monthly(used),
        calls: used.sum { |key| calls[key.id] },
        previous_calls: previous,
        above_guide: used.sum { |key| above_guide(key) },
        started_on: started_on(keys),
        stopped_on: stopped_on(keys),
      )
    end

    # nil for any month there are no figures for
    def monthly(keys)
      months.map do |month|
        keys.sum { |key| by_month[[key.id, month.starts_on]].to_i } if month.known?
      end
    end

    # Added up by month, as guides are. Azure blocks anything over a limit.
    def above_guide(key)
      return 0 if !key.monthly_calls || key.plan&.quota_tracked?

      months.sum do |month|
        [by_month_on_plan[[key.id, month.starts_on]].to_i - key.monthly_calls, 0].max
      end
    end

    def started_on(keys)
      first = keys.filter_map { |key| first_and_last[key.id]&.first }.min
      first if period.days.cover?(first) && starts_known?(first)
    end

    def stopped_on(keys)
      last = keys.filter_map { |key| first_and_last[key.id]&.last }.max
      last if period.days.cover?(last) && stops_known?(last)
    end

    # How many did in a month or year. nil if we can't tell yet.
    def started_and_stopped(period)
      started, stopped =
        %i[started_on stopped_on].map do |event|
          organisations.count { |line| period.days.cover?(line[event]) }
        end

      {
        started: (started if starts_known?(period.starts_on)),
        stopped: (stopped if stops_known?(period.starts_on)),
      }
    end

    # Someone whose first call was soon after our figures start might have made others before
    def starts_known?(date)
      first_known_day.present? && first_known_day + Health::IDLE_AFTER <= date
    end

    def stops_known?(date)
      date < Health::IDLE_AFTER.ago.to_date
    end

    def first_known_day
      @first_known_day ||= Sync.known_from&.to_date
    end

    def by_organisation
      Organisations.new(domains).group(customers.sort_by { |key| -calls[key.id] })
    end

    def customers
      keys.last
    end

    def ours
      keys.first
    end

    def keys
      @keys ||=
        Key
          .includes(:plan, :api, :group, user: :primary_email)
          .partition { |key| key.agreed == "ours" }
    end

    # What the dashboard knows about each key, for the window that opens from it
    def rows
      @rows ||=
        Dashboard
          .new(@guardian)
          .rows_for(customers.select { |key| calls[key.id] > 0 })
          .index_by { |row| row[:id] }
    end

    # { key id => successful calls }
    def calls
      @calls ||=
        by_month.each_with_object(Hash.new(0)) { |((id, _), calls), sums| sums[id] += calls }
    end

    def by_month
      @by_month ||= Usage.daily.where(starts_at: period.days).successful_by_month
    end

    # A guide says nothing about calls they made on another plan
    def by_month_on_plan
      @by_month_on_plan ||=
        Usage.daily.on_current_plan.where(starts_at: period.days).successful_by_month
    end

    # The same days of the year before. nil if we don't have them all.
    def previous_calls
      return @previous_calls if defined?(@previous_calls)

      days = period.days
      from, to = [days.begin, days.end].map(&:prev_year)
      comparable = days.count >= SHORTEST && Sync.known?(from.beginning_of_day)
      @previous_calls =
        (Usage.daily.where(starts_at: from..to).group(:key_id).sum(:success) if comparable)
    end

    # { key id => the days of its first and last successful calls }
    def first_and_last
      @first_and_last ||=
        Usage
          .daily
          .where(success: 1..)
          .group(:key_id)
          .pluck(:key_id, *%w[MIN MAX].map { |which| Arel.sql("#{which}(starts_at)::date") })
          .to_h { |id, *days| [id, days] }
    end

    def domains
      @domains ||= EmailDomains.new
    end
  end
end
