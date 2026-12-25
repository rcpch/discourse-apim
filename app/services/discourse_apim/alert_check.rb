# frozen_string_literal: true

module DiscourseApim
  # Looks for keys that need somebody's attention. People stop reading alerts that
  # are often wrong, so each key is compared with its own last few weeks.
  class AlertCheck
    WEEKS = QuietSpell::WEEKS
    MAX_QUIET = 7.days

    # Some keys always have a lot of calls rejected, such as when people often type in
    # values that aren't valid, so it also has to be worse than it has been lately
    ERROR_HOURS = 6
    ERROR_SHARE = 0.5
    WORSE_THAN_BEFORE = 1.25

    # If it's happening to lots of keys at once it's a holiday, or a problem with the
    # service, so telling each customer to check their own system would be wrong. On a
    # normal day under a fifth are quiet, and at Christmas over half are.
    WIDESPREAD_KEYS = 4
    WIDESPREAD_ERRORS = 1 / 2r
    WIDESPREAD_QUIET = 1 / 3r
    QUIET_HOURS = 3

    # The least time between alerts about a limit that resets often
    LIMIT_ALERT_GAP = 1.week

    SILENT_AFTER = 3.days
    STALE_AFTER = 14.days

    # Whether "errors" or "quiet" is happening to lots of keys now, or "silent" if nobody's
    # making any calls, for the dashboard
    def self.widespread(now: Time.now.utc)
      return "silent" if silent?
      %w[errors quiet].find { |kind| last_widespread(kind)&.after?(now - 2.hours) }
    end

    # When nobody has made a call for days, the logs are more likely to have stopped
    def self.silent?
      synced_at = Sync.last_synced_at
      synced_at.present? && !Usage.daily.exists?(starts_at: (synced_at - SILENT_AFTER)..)
    end

    def self.last_widespread(kind)
      PluginStore.get(Sync::STORE, "widespread_#{kind}")&.then { |time| Time.zone.parse(time) }
    end

    def initialize(now: Time.now.utc)
      @now = now.utc
      @until = @now.beginning_of_hour
    end

    # Returns the alerts that are new
    def run
      @keys = Key.where(state: "active").includes(:plan, :api, :user, :group).index_by(&:id)
      @allowances = Allowance.for(@keys.values, now: @now)
      resolve

      limits + errors + quiet
    end

    private

    def limits
      @allowances.filter_map do |key_id, allowance|
        reached = Alert.limit_kinds(allowance).select { |_, share| allowance.share >= share }.keys
        next if reached.empty?

        # Going straight from 50% to 100% should only send one alert
        period = allowance.counts_from.iso8601
        known =
          Alert.where(key_id: key_id, period: period, kind: Alert::LIMIT_KINDS.keys).pluck(:kind)
        most = reached.first
        next if known.include?(most) || (allowance.resets_often? && raised_lately?(key_id, most))

        details = allowance.as_json.stringify_keys
        reached
          .drop(1)
          .each do |kind|
            Alert.raise_once(@keys[key_id], kind, period, details)&.update!(resolved_at: @now)
          end
        Alert.open.where(key_id: key_id, kind: known).update_all(resolved_at: @now)
        Alert.raise_once(@keys[key_id], most, period, details)
      end
    end

    def raised_lately?(key_id, kind)
      Alert.exists?(key_id: key_id, kind: kind, created_at: (@now - LIMIT_ALERT_GAP)..)
    end

    def errors
      busy = recent_calls.values.select { |calls, _| calls >= Health::MIN_REJECTED }
      failing_keys = busy.map { |counts| failing?(*counts) }
      return [] if widespread?("errors", failing_keys, WIDESPREAD_ERRORS)

      open = Alert.open.where(kind: "errors").pluck(:key_id)
      failing = recent_calls.select { |_, counts| failing?(*counts) }.except(*open)
      worst = worst_shares(failing.keys)

      failing.filter_map do |key_id, (calls, rejected)|
        share = rejected.to_f / calls
        next if share <= worst[key_id].to_f * WORSE_THAN_BEFORE

        Alert.raise_once(
          @keys[key_id],
          "errors",
          @until.iso8601,
          "calls" => calls,
          "rejected" => rejected,
          "percent" => (share * 100).round,
          "until" => @now.iso8601,
          "api" => api_to_blame(@keys[key_id]),
        )
      end
    end

    # The name of the API, if that's what's wrong and customers can be told
    def api_to_blame(key)
      return if !SiteSetting.discourse_apim_show_api_problems

      @api_problems ||=
        ApiHealth.for(Api.all, today: @now.to_date).values.flat_map(&:current_problems)
      @api_problems.find { |problem| problem.to_blame_for?(key) }&.api&.name
    end

    def failing?(calls, rejected)
      rejected >= Health::MIN_REJECTED && rejected.to_f / calls >= ERROR_SHARE
    end

    def quiet
      return [] if !enough_history? || widespread?("quiet", quiet_lately, WIDESPREAD_QUIET)

      open = Alert.open.where(kind: "quiet").pluck(:key_id)
      count_from = self.class.last_widespread("quiet")

      stopped(@keys.keys - open).filter_map do |key_id, calls|
        spell = QuietSpell.new(calls, @until, count_from: count_from)
        next if !spell.unusual?

        Alert.raise_once(
          @keys[key_id],
          "quiet",
          spell.started_at.iso8601,
          "since" => spell.started_at.iso8601,
          "usual_calls" => spell.usual_calls,
        )
      end
    end

    def resolve
      # A key that's been posted isn't safe until it's replaced, however long that takes
      open = Alert.open.where.not(kind: "leaked")
      open
        .where.not(key_id: @keys.keys)
        .or(open.where(created_at: ...(@now - STALE_AFTER)))
        .update_all(resolved_at: @now)

      Alert
        .open
        .where(kind: Alert::LIMIT_KINDS.keys)
        .each do |alert|
          allowance = @allowances[alert.key_id]
          current = allowance && allowance.counts_from.iso8601 == alert.period
          if !current || allowance.share < Alert::LIMIT_KINDS[alert.kind]
            alert.update!(resolved_at: @now)
          end
        end

      Alert
        .open
        .where(kind: "errors")
        .each do |alert|
          calls, rejected = recent_calls[alert.key_id]
          recovered = calls.to_i >= Health::MIN_REJECTED && !failing?(calls, rejected)
          alert.update!(resolved_at: @now) if recovered || !used_today.include?(alert.key_id)
        end

      Alert
        .open
        .where(kind: "quiet")
        .each do |alert|
          back =
            Usage.hourly.exists?(key_id: alert.key_id, starts_at: Time.zone.parse(alert.period)..)
          alert.update!(resolved_at: @now) if back
        end

      Key.where(id: Alert.open.where(kind: "leaked").select(:key_id)).each(&:resolve_leaks)
    end

    # { key id => [calls, rejected] } for the last few hours
    def recent_calls
      @recent_calls ||=
        Usage
          .hourly
          .where(key_id: @keys.keys, starts_at: (@until - ERROR_HOURS.hours)..)
          .group(:key_id)
          .pluck(:key_id, Arel.sql("SUM(success + #{rejected})"), Arel.sql("SUM(#{rejected})"))
          .to_h { |key_id, *counts| [key_id, counts] }
          .reject { |_, (calls, _)| calls.zero? }
    end

    # Azure blocks calls once a limit is reached, and that has its own alert
    def rejected
      @rejected ||=
        begin
          limited = @allowances.select { |_, allowance| allowance.enforced }.keys
          blocked =
            "CASE WHEN key_id IN (#{limited.join(",")}) THEN 0 ELSE blocked END" if limited.any?
          "failed + other + #{blocked || "blocked"}"
        end
    end

    # The highest share of calls each key has had rejected over the same number of hours
    def worst_shares(key_ids)
      return {} if key_ids.empty?

      DB
        .query(
          <<~SQL,
          SELECT key_id, MAX(rejected::float / calls) AS share
          FROM (
            SELECT key_id, SUM(success + #{rejected}) OVER hours AS calls, SUM(#{rejected}) OVER hours AS rejected
            FROM discourse_apim_usages
            WHERE hourly AND key_id IN (:key_ids) AND starts_at >= :from AND starts_at < :to
            WINDOW hours AS (
              PARTITION BY key_id ORDER BY starts_at
              RANGE BETWEEN INTERVAL '#{ERROR_HOURS - 1} hours' PRECEDING AND CURRENT ROW
            )
          ) AS periods
          WHERE rejected >= :least
          GROUP BY key_id
        SQL
          key_ids: key_ids,
          from: @until - WEEKS.weeks,
          to: @until - ERROR_HOURS.hours,
          least: Health::MIN_REJECTED,
        )
        .to_h { |row| [row.key_id, row.share] }
    end

    def used_today
      @used_today ||=
        Usage.hourly.where(starts_at: (@now - 24.hours)..).distinct.pluck(:key_id).to_set
    end

    def enough_history?
      @keys.any? && Sync.known?(@until - WEEKS.weeks - MAX_QUIET)
    end

    # Yields { hour => calls } for each key that hasn't been used for a while
    def stopped(key_ids)
      last_used = Usage.hourly.where(key_id: key_ids).group(:key_id).maximum(:starts_at)
      quiet = (@until - MAX_QUIET)..(@until - QuietSpell::MISSED_HOURS.hours)

      last_used
        .select { |_, time| quiet.cover?(time) }
        .keys
        .each_slice(100)
        .flat_map do |ids|
          Usage
            .hourly
            .where(key_id: ids, starts_at: (@until - WEEKS.weeks - MAX_QUIET)..)
            .pluck(:key_id, :starts_at, Arel.sql(Usage::TOTAL))
            .group_by(&:first)
            .transform_values { |rows| rows.to_h { |_, time, calls| [time, calls] } }
            .to_a
        end
    end

    # For each key, whether it's had no calls in the last few hours it's usually used
    def quiet_lately
      DB.query_single(
        <<~SQL,
          SELECT NOT BOOL_OR(used)
          FROM (
            SELECT
              usual.key_id,
              calls.key_id IS NOT NULL AS used,
              ROW_NUMBER() OVER (PARTITION BY usual.key_id ORDER BY usual.hour DESC) AS position
            FROM (
              SELECT key_id, starts_at + week * INTERVAL '7 days' AS hour
              FROM discourse_apim_usages
              CROSS JOIN GENERATE_SERIES(1, :weeks) AS week
              WHERE hourly
                AND key_id IN (:key_ids)
                AND starts_at >= :until::timestamp - week * INTERVAL '7 days' - INTERVAL '2 days'
                AND starts_at < :until::timestamp - week * INTERVAL '7 days'
              GROUP BY 1, 2
              HAVING COUNT(*) >= :usual_weeks
            ) AS usual
            LEFT JOIN discourse_apim_usages AS calls
              ON calls.hourly AND calls.key_id = usual.key_id AND calls.starts_at = usual.hour
          ) AS recent
          WHERE position <= :hours
          GROUP BY key_id
          HAVING COUNT(*) = :hours
        SQL
        key_ids: @keys.keys,
        until: @until,
        weeks: WEEKS,
        usual_weeks: QuietSpell::USUAL_WEEKS,
        hours: QUIET_HOURS,
      )
    end

    # Takes whether it's happening to each key
    def widespread?(kind, keys, share)
      return false if keys.size < WIDESPREAD_KEYS || keys.count(true) <= keys.size * share

      PluginStore.set(Sync::STORE, "widespread_#{kind}", @until.iso8601)
      true
    end
  end
end
