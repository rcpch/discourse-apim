# frozen_string_literal: true

module DiscourseApim
  # Calls that Azure blocked because a key had used up the limit of the plan it's on now
  class TurnedAway
    # The reports miss a few calls, and we don't know what time of day the rest were
    NEARLY_ALL = 0.9

    # { key => { date => calls } }
    def self.by_day(keys, from)
      Sync.logs_problem ? from_reports(keys, from) : from_logs(keys, from)
    end

    def self.from_logs(keys, from)
      add_up(keys, CallError.where(reason: "QuotaExceeded", starts_at: from..), :calls)
    end
    private_class_method :from_logs

    # The reports only say that calls were blocked, which could be for other reasons, so this
    # leaves out any from before the limit had been used up
    def self.from_reports(keys, from)
      keys = keys.select { |key| key.plan&.quota_tracked? }
      longest = keys.map { |key| key.plan.quota_seconds }.max.to_i
      usage = Usage.daily.where(starts_at: (from - longest)..)
      successful = add_up(keys, usage, :success)

      add_up(keys, Usage.daily.where(starts_at: from..).where("blocked > 0"), :blocked)
        .to_h do |key, days|
          [key, days.select { |date, _| used_up?(key, date, successful[key] || {}) }]
        end
        .reject { |_, days| days.empty? }
    end
    private_class_method :from_reports

    # The limit could have reset part way through the day
    def self.used_up?(key, date, successful)
      day = date.in_time_zone("UTC")

      [day, day.end_of_day].any? do |time|
        period = key.limit_reset_at(time).utc.to_date..date
        successful.sum { |other, calls| period.cover?(other) ? calls : 0 } >=
          key.plan.quota_calls * NEARLY_ALL
      end
    end
    private_class_method :used_up?

    def self.add_up(keys, scope, column)
      by_id = keys.index_by(&:id)

      scope
        .where(key_id: by_id.keys)
        .group(:key_id, Arel.sql("starts_at::date"))
        .sum(column)
        .each_with_object({}) do |((id, date), calls), found|
          key = by_id[id]
          next if key.plan_changed_at && date <= key.plan_changed_at.to_date
          (found[key] ||= {})[date] = calls.to_i
        end
    end
    private_class_method :add_up
  end
end
