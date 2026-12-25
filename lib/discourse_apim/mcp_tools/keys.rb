# frozen_string_literal: true

module DiscourseApim
  module McpTools
    class ListKeys < Tool
      IDENTIFIER = "discourse_apim_list_keys"
      TITLE = "List API keys"
      DESCRIPTION = <<~TEXT.squish
        Lists the API keys that belong to the user and their groups. For each, says what it's for,
        its plan and status, its calls in the last 30 days, how much of its limit is left, which
        APIs it can call, any problems those APIs have now, and anything the user needs to do about
        it. If asked_if_still_needed says it's waiting or overdue, they can answer on the page at
        url. If it says turned_off, they can turn the key back on there. Never returns a key itself:
        people get, copy and replace those on that page too.
      TEXT
      INPUT_SCHEMA = Schema.object
      OUTPUT_SCHEMA =
        Schema.object(updated_at: UPDATED_AT, url: Schema::STRING, keys: Schema::OBJECT_ARRAY)

      def result
        {
          updated_at: Sync.last_synced_at,
          url: url(DiscourseApim.owner_path(guardian.user)),
          keys: keys.map { |key| describe(key) },
        }
      end

      private

      def keys
        @keys ||=
          Key
            .held_by(guardian.user)
            .includes(:plan, :api, :user, :group, :open_notices, :plan_request, idle_check: :notice)
            .order(:id)
            .to_a
      end

      def describe(key)
        stats = health[key.id]

        {
          id: key.id,
          plan: key.name,
          group: key.group && DiscourseApim.owner_name(key.group),
          organisation: key.organisation,
          purpose: key.purpose,
          status: stats.status,
          last_called_at: key.last_called_at,
          last_30_days: last_30_days(stats),
          limit: limit(stats.allowance),
          other_limits: other_limits(key.plan),
          apis:
            apis.values_at(*key.api_ids).compact.map { |api| { id: api.azure_id, name: api.name } },
          api_problems: api_problems(key),
          notice_from_team: notice(key),
          asked_if_still_needed: idle_check(key),
          found_in_post: leak(stats.leaked),
          replacing_since: key.replacing_since,
          waiting_to_move_to: key.plan_request&.plan,
          url: url(DiscourseApim.owner_path(key.owner)),
        }
      end

      def limit(allowance)
        return if !allowance

        {
          calls: allowance.limit,
          used: allowance.used,
          remaining: allowance.remaining,
          blocks_calls: allowance.enforced,
          resets_at: allowance.ends_at,
          runs_out_at: allowance.runs_out_at,
        }
      end

      # The ones that reset too often for us to say how close it is
      def other_limits(plan)
        return [] if !plan

        limits = [[plan.rate_calls, plan.rate_seconds]]
        limits << [plan.quota_calls, plan.quota_seconds] if !plan.quota_tracked?
        limits.select(&:all?).map { |calls, seconds| { calls:, seconds: } }
      end

      def api_problems(key)
        @api_problems ||= ApiHealth.problems_by_key(keys)
        (@api_problems[key.id] || []).map do |problem|
          ApiProblemSerializer.new(problem, root: false, key:).as_json
        end
      end

      def notice(key)
        return if !key.notice
        OwnerNoticeSerializer.new(key.notice, scope: guardian, root: false).as_json
      end

      def idle_check(key)
        return if !key.idle_check
        IdleCheckSerializer.new(key.idle_check, scope: guardian, root: false).as_json
      end

      def leak(details)
        { at: details["at"], others_could_have_seen_it: details["seen"] } if details
      end

      def health
        @health ||= Health.for(keys)
      end

      def apis
        @apis ||= Api.where(azure_id: keys.flat_map(&:api_ids)).index_by(&:azure_id)
      end
    end

    class GetKeyUsage < Tool
      IDENTIFIER = "discourse_apim_get_key_usage"
      TITLE = "Get API key usage"
      DESCRIPTION = <<~TEXT.squish
        Shows how an API key has been used: calls each day (in UTC), which endpoints they were to,
        and successful calls in each month and year. For calls that went wrong, says why, how to put
        it right and when it last happened, which is useful for finding out why an integration is
        failing. If problems_known_from is null, this site can't tell why. Get key_id from
        discourse_apim_list_keys, or from discourse_apim_list_customers for a customer's key.
      TEXT
      INPUT_SCHEMA =
        Schema.object(
          optional: %w[days],
          key_id: Schema::INTEGER,
          days: {
            type: "integer",
            minimum: 1,
            maximum: 90,
            description: "How many days to go back. 30 if left out.",
          },
        )
      OUTPUT_SCHEMA =
        Schema.object(
          updated_at: UPDATED_AT,
          url: Schema::STRING,
          days: Schema::OBJECT_ARRAY,
          endpoints: Schema::OBJECT_ARRAY,
          problems: Schema::OBJECT_ARRAY,
          problems_known_from: Schema::STRING_OR_NULL,
          years: Schema::OBJECT_ARRAY,
        )

      def result
        key = own_key || customers_key || fail_with("key_not_found")
        from = (arguments.fetch("days", 30) - 1).days.ago
        endpoints = EndpointSummary.new(guardian, from).by_key([key])[key.id] || []
        problems = ErrorSummary.new(guardian, from).by_key([key])[key.id] || []

        {
          updated_at: Sync.last_synced_at,
          url: own_key ? url(DiscourseApim.owner_path(key.owner)) : customer_url(key.id),
          days: DailyUsage.new(key).since(from).map { |day| describe_day(day) },
          endpoints: endpoints.map { |endpoint| with_url(endpoint) },
          problems: problems.map { |problem| with_url(problem.except(:cause, :keys)) },
          problems_known_from: Sync.errors_known_from&.to_date,
          years: YearlyUsage.new([key]).for(key).map { |year| describe_year(year) },
        }
      end

      private

      def own_key
        return @own_key if defined?(@own_key)
        @own_key = Key.held_by(guardian.user).find_by(id: arguments["key_id"])
      end

      # For your team, if they've agreed to let it know about customers
      def customers_key
        return if !guardian.can_see_apim_dashboard?

        request_context.ensure_scopes!(CUSTOMERS_SCOPE)
        Key.find_by(id: arguments["key_id"])
      end

      def describe_day(day)
        { date: day[:date], successful_calls: day[:success], rejected_calls: day[:rejected] }
      end

      def describe_year(year)
        months = year.period.months.map(&:id).zip(year.months).to_h.compact
        { name: year.name, successful_calls: year.calls, successful_calls_by_month: months }
      end
    end
  end
end
