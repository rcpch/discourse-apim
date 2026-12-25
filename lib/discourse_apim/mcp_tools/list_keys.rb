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
  end
end
