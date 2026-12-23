# frozen_string_literal: true

module DiscourseApim
  # Which keys need more calls than they're allowed: ones that reach a limit Azure enforces,
  # and ones that go over a guide. It also finds a plan that would suit them.
  class Demand
    DAYS = 90
    # This one and the three before
    MONTHS = 4

    # The calls that were turned away, and the most it tried to make in any 30 days
    Blocked = Struct.new(:calls, :days, :last_on, :needs, keyword_init: true)
    # The latest month it went over in, how many of the last few it has, and the most it made
    Over = Struct.new(:month, :calls, :limit, :months, :needs, keyword_init: true)

    def initialize(keys, now: Time.now.utc)
      @keys = keys.select(&:active?)
      @now = now.utc
    end

    # { key => Blocked }
    def blocked
      @blocked ||=
        begin
          limited = @keys.select { |key| key.plan&.quota_calls }
          start = @now.beginning_of_day - (DAYS - 1).days
          from = [start, Sync.errors_known_from&.beginning_of_day].compact.max
          turned_away =
            by_day(CallError.where(reason: "QuotaExceeded"), limited, from, "SUM(calls)")
          successful = by_day(Usage.daily, turned_away.keys, from, "SUM(success)")

          turned_away.to_h do |key, days|
            tried = days.merge(successful[key] || {}) { |_, a, b| a + b }
            [
              key,
              Blocked.new(
                calls: days.values.sum,
                days: days.size,
                last_on: days.keys.max,
                needs: most_in_30_days(tried),
              ),
            ]
          end
        end
    end

    # { key => Over }
    def over
      @over ||=
        begin
          guided = @keys.select { |key| key.monthly_calls && !key.plan&.quota_tracked? }

          successful_by_month(guided)
            .filter_map do |key, months|
              limit = key.monthly_calls
              over = months.select { |_, calls| calls > limit }
              next if over.empty?

              month, calls = over.max_by(&:first)
              [key, Over.new(month:, calls:, limit:, months: over.size, needs: over.values.max)]
            end
            .to_h
        end
    end

    # The smallest plan on offer that would be enough, and that has everything the key can use
    # now. nil if there isn't one, or if the plan it's on should be enough.
    def plan_for(key, calls)
      return if key.plan&.monthly_calls.to_i >= calls

      @plans ||= Plan.for_customers.select(&:monthly_calls).sort_by(&:monthly_calls)
      apis = key.api_ids
      @plans.find { |plan| plan.monthly_calls >= calls && (apis - plan.api_ids).empty? }
    end

    private

    # { key => { date => calls } }
    def by_day(scope, keys, from, sum)
      by_key(scope.where(starts_at: from..), keys, Arel.sql("starts_at::date"), sum)
    end

    def most_in_30_days(days)
      days.keys.map { |last| days.sum { |date, n| date.between?(last - 29, last) ? n : 0 } }.max
    end

    # { key => { first of the month => calls } }
    def successful_by_month(keys)
      from = @now.beginning_of_month - (MONTHS - 1).months
      month = Arel.sql("DATE_TRUNC('month', starts_at)::date")
      by_key(Usage.daily.where(starts_at: from..), keys, month, "SUM(success)")
    end

    def by_key(scope, keys, period, sum)
      ids = keys.index_by(&:id)

      scope
        .where(key_id: ids.keys)
        .group(:key_id, period)
        .pluck(:key_id, period, Arel.sql("#{sum}::bigint"))
        .group_by(&:first)
        .to_h { |id, rows| [ids[id], rows.to_h { |_, date, calls| [date, calls] }] }
    end
  end
end
