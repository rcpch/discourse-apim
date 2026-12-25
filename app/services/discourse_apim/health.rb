# frozen_string_literal: true

module DiscourseApim
  # Recent figures and a one-word status for a set of keys
  class Health
    DAYS = 30
    IDLE_AFTER = 90.days
    MIN_REJECTED = 20
    FAILING_SHARE = 0.2

    NEEDS_ATTENTION = %w[limit_reached gone_quiet failing near_limit]

    Stats =
      Struct.new(
        :key,
        :calls,
        :rejected,
        :previous_calls,
        :average_ms,
        :day_calls,
        :day_rejected,
        :allowance,
        :alerts,
        # Whether we've had any figures from Azure yet
        :usage_known,
        # Set if the key is older than the figures, so it might have been used before then
        :known_from,
        keyword_init: true,
      ) do
        def status(now = Time.now.utc)
          return "suspended" if !key.active?
          return "unknown" if !usage_known
          return "limit_reached" if allowance&.blocking?
          return "gone_quiet" if alerts.key?("quiet")
          return "failing" if alerts.key?("errors") || Health.failing?(day_calls, day_rejected)
          return "near_limit" if allowance&.near_limit?
          return "over_guide" if allowance&.over_guide?
          return known_from ? "idle" : "never_used" if !key.last_called_at
          return "idle" if key.last_called_at < now - IDLE_AFTER
          "working"
        end

        def needs_attention?
          NEEDS_ATTENTION.include?(status)
        end

        # What made it "gone_quiet" or "failing"
        def problem
          case status
          when "gone_quiet"
            alerts["quiet"].slice("since")
          when "failing"
            alerts["errors"]&.slice("percent", "calls", "until") ||
              { "percent" => (day_rejected * 100.0 / day_calls).round, "calls" => day_calls }
          end
        end

        # Set if it's been posted here, and hasn't been replaced since
        def leaked
          alerts["leaked"]&.slice("at", "seen")
        end
      end

    def self.failing?(calls, rejected)
      rejected >= MIN_REJECTED && rejected.to_f / calls >= FAILING_SHARE
    end

    # Returns { key id => stats }
    def self.for(keys, now: Time.now.utc)
      keys = keys.to_a
      ids = keys.map(&:id)
      since = now.beginning_of_day - (DAYS - 1).days

      months = month_sums(ids, since)
      days =
        Usage
          .hourly
          .where(key_id: ids, starts_at: (now - 24.hours)..)
          .group(:key_id)
          .pluck(:key_id, Arel.sql("SUM(#{Usage::TOTAL})"), Arel.sql("SUM(#{Usage::REJECTED})"))
          .to_h { |id, calls, rejected| [id, [calls, rejected]] }
      alerts = Alert.open.where(key_id: ids).order(:id).group_by(&:key_id)
      usage_known = Sync.last_synced_at.present?
      allowances = usage_known ? Allowance.for(keys, now: now) : {}
      known_from = Sync.known_from
      previous_known = Sync.known?(since - DAYS.days)

      keys.to_h do |key|
        month = months[key.id]
        day_calls, day_rejected = days[key.id] || [0, 0]
        [
          key.id,
          Stats.new(
            key: key,
            calls: month&.calls.to_i,
            rejected: month&.rejected.to_i,
            previous_calls: previous_known ? month&.previous_calls.to_i : nil,
            average_ms: month&.average_ms&.round,
            day_calls: day_calls,
            day_rejected: day_rejected,
            allowance: allowances[key.id],
            alerts: (alerts[key.id] || []).to_h { |alert| [alert.kind, alert.details] },
            usage_known: usage_known,
            known_from: known_from&.after?(key.azure_created_at || known_from) ? known_from : nil,
          ),
        ]
      end
    end

    def self.month_sums(ids, since)
      return {} if ids.empty?

      DB.query(<<~SQL, ids: ids, since: since, before: since - DAYS.days).index_by(&:key_id)
          SELECT key_id,
                 SUM(#{Usage::TOTAL}) FILTER (WHERE starts_at >= :since) AS calls,
                 SUM(#{Usage::REJECTED}) FILTER (WHERE starts_at >= :since) AS rejected,
                 SUM(#{Usage::TOTAL}) FILTER (WHERE starts_at < :since) AS previous_calls,
                 SUM(average_ms * (#{Usage::TOTAL})) FILTER (WHERE starts_at >= :since)
                   / NULLIF(SUM(#{Usage::TOTAL}) FILTER (WHERE starts_at >= :since), 0) AS average_ms
          FROM discourse_apim_usages
          WHERE NOT hourly AND key_id IN (:ids) AND starts_at >= :before
          GROUP BY key_id
        SQL
    end
    private_class_method :month_sums
  end
end
