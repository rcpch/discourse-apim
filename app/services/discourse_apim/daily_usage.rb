# frozen_string_literal: true

module DiscourseApim
  # Calls per day for charts, including the days with none
  class DailyUsage
    def initialize(keys)
      @keys = keys
    end

    def self.by_key(keys, from)
      rows =
        Usage
          .daily
          .where(key_id: keys.map(&:id), starts_at: from.beginning_of_day..)
          .pluck(:key_id, :starts_at, :success, Arel.sql(Usage::REJECTED))
          .group_by(&:first)

      keys.to_h { |key| [key.id, fill(from, (rows[key.id] || []).map { |row| row.drop(1) })] }
    end

    def self.fill(from, rows)
      by_day = rows.to_h { |time, success, rejected| [time.to_date, [success, rejected]] }

      (from.utc.to_date..Time.now.utc.to_date).map do |date|
        success, rejected = by_day[date] || [0, 0]
        { date: date.iso8601, success: success, rejected: rejected }
      end
    end

    def since(time)
      rows =
        Usage
          .daily
          .where(key_id: @keys, starts_at: time.utc.beginning_of_day..)
          .group(:starts_at)
          .pluck(:starts_at, Arel.sql("SUM(success)"), Arel.sql("SUM(#{Usage::REJECTED})"))

      self.class.fill(time.utc, rows)
    end
  end
end
