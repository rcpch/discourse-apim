# frozen_string_literal: true

module DiscourseApim
  # How much of a plan's limit a key has used in the current period. Azure enforces
  # some limits by blocking calls. The rest are guides an admin has set here, which
  # never block anything.
  class Allowance
    NEARLY = 0.75

    attr_reader :limit, :starts_at, :ends_at, :counts_from, :enforced, :used
    attr_accessor :daily_rate

    # Returns { key id => allowance } for the keys that have a limit
    def self.for(keys, now: Time.now.utc)
      allowances =
        keys.filter_map { |key| new_for(key, now)&.then { |allowance| [key.id, allowance] } }.to_h
      return {} if allowances.empty?

      hourly, daily = allowances.partition { |_, allowance| allowance.needs_hours? }
      used = sums(hourly.to_h, true).merge(sums(daily.to_h, false))
      week =
        Usage
          .daily
          .where(
            key_id: allowances.keys,
            starts_at: (now.beginning_of_day - 7.days)...now.beginning_of_day,
          )
          .group(:key_id)
          .calls_by_group

      allowances.each do |key_id, allowance|
        allowance.used = used[key_id].to_i
        allowance.daily_rate = week[key_id].to_i / 7.0
      end
    end

    def self.new_for(key, now)
      plan = key.plan
      guide = key.guide_calls_per_month || plan&.guide_calls_per_month

      if plan&.quota_tracked?
        starts_at = key.limit_reset_at(now)
        ends_at = starts_at + plan.quota_seconds
        limit = plan.quota_calls
      elsif guide
        starts_at = now.beginning_of_month
        ends_at = starts_at.next_month
        limit = guide
      else
        return
      end

      moved_at = key.plan_changed_at
      new(limit, starts_at, ends_at, now, enforced: plan&.quota_tracked? || false, moved_at:)
    end

    def self.sums(allowances, hourly)
      return {} if allowances.empty?

      periods =
        allowances.map do |id, a|
          # The nearest hour, as these rarely start on one
          from =
            hourly ? (a.counts_from + 30.minutes).beginning_of_hour : a.counts_from.beginning_of_day
          times = [from, a.ends_at].map { |time| "'#{time.to_formatted_s(:db)}'::timestamp" }
          "(#{id.to_i}, #{times.join(", ")})"
        end

      # Azure only counts successful calls towards a quota
      DB.query(<<~SQL, hourly: hourly).to_h { |row| [row.key_id, row.used] }
          SELECT periods.key_id, SUM(success) AS used
          FROM (VALUES #{periods.join(", ")}) AS periods(key_id, starts_at, ends_at)
          JOIN discourse_apim_usages usages
            ON usages.key_id = periods.key_id
           AND usages.hourly = :hourly
           AND usages.starts_at >= periods.starts_at
           AND usages.starts_at < periods.ends_at
          GROUP BY periods.key_id
        SQL
    end
    private_class_method :sums

    def initialize(limit, starts_at, ends_at, now, enforced:, moved_at: nil)
      @limit = limit
      @starts_at = starts_at
      @ends_at = ends_at
      # What it used on another plan isn't part of this one's allowance
      @counts_from = moved_at&.between?(starts_at, now) ? moved_at : starts_at
      @now = now
      @enforced = enforced
      @used = 0
      @daily_rate = 0
    end

    # Azure's reports can be slightly ahead of the count it enforces limits with
    def used=(calls)
      @used = enforced ? [calls, limit].min : calls
    end

    # Days are exact for a calendar month, but not for a period starting mid-morning
    def needs_hours?
      (enforced || counts_from > starts_at) && counts_from >= @now - Usage::HOURLY_RETENTION
    end

    # Such as daily. Getting close to one of these is normal for some keys.
    def resets_often?
      ends_at - starts_at < 1.week
    end

    def share
      used.to_f / limit
    end

    def blocking?
      enforced && share >= 1
    end

    def near_limit?
      enforced && !resets_often? && share >= NEARLY && share < 1
    end

    def over_guide?
      !enforced && share > 1
    end

    def remaining
      [limit - used, 0].max
    end

    # When it will run out at the last week's rate, if that's before it resets
    def runs_out_at
      return if resets_often? || remaining.zero? || !daily_rate.positive?

      time = @now + (remaining / daily_rate).days
      time if time < ends_at
    end

    def as_json(*)
      {
        limit: limit,
        used: used,
        remaining: remaining,
        percent: (share * 100).floor,
        enforced: enforced,
        starts_at: starts_at,
        counts_from: counts_from,
        ends_at: ends_at,
        resets_often: resets_often?,
        runs_out_at: runs_out_at,
      }
    end
  end
end
