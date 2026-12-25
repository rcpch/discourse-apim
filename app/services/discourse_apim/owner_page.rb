# frozen_string_literal: true

module DiscourseApim
  # Everything on a person's or group's API keys page
  class OwnerPage
    CHART_DAYS = 30

    def initialize(owner, guardian)
      @owner = owner
      @guardian = guardian
    end

    def as_json(*)
      {
        owner: {
          name: group? ? @owner.name : @owner.username,
          title: DiscourseApim.owner_name(@owner),
          is_group: group?,
          is_self: own?,
          can_manage: can_manage?,
        },
        ready: Sync.keys_synced_at.present?,
        synced_at: Sync.last_synced_at,
        out_of_date: Sync.last_synced_at.present? && Sync.last_synced_at < 2.hours.ago,
        keys: keys,
        plans: plans,
        reports: reports,
        help_group: help_group,
        assistant_address: assistant_address,
      }
    end

    # nil if there's nothing to choose
    def reports
      return if (!group? && !own?) || Recipient.choices.one?
      recipient = Recipient.for_user(@guardian.user, @owner)

      {
        choices: Recipient.choices,
        frequency: recipient.current_choice,
        go_live_until: recipient.go_live_watch? ? recipient.go_live_until : nil,
        email: @guardian.user.email,
        is_member: member?,
        mailboxes:
          group? ? Recipient.for_owner(@owner).mailboxes.order(:email).map { |m| mailbox(m) } : [],
      }
    end

    private

    def group?
      @owner.is_a?(Group)
    end

    def own?
      @owner == @guardian.user
    end

    def can_manage?
      return @can_manage if defined?(@can_manage)
      @can_manage = @guardian.can_manage_apim_owner?(@owner)
    end

    # Rather than an admin looking at somebody else's
    def member?
      return own? if !group?
      return @member if defined?(@member)
      @member = @owner.group_users.exists?(user_id: @guardian.user.id)
    end

    # nil unless there's a team to ask, and its settings let this person message it
    def help_group
      team = DiscourseApim.team
      team.name if team && member? && @guardian.can_send_private_message?(team)
    end

    # It would tell anybody else about their own keys, rather than these
    def assistant_address
      McpTools.address_for(@guardian.user, McpTools::ListKeys) if member?
    end

    def mailbox(recipient)
      {
        id: recipient.id,
        email: recipient.email,
        frequency: recipient.current_choice,
        confirmed: recipient.confirmed_at.present?,
      }
    end

    def owned
      @owned ||=
        Key
          .owned_by(@owner)
          .includes(
            :plan,
            :api,
            :user,
            :group,
            :open_notices,
            idle_check: :notice,
            plan_request: :created_by,
          )
          .to_a
    end

    def keys
      stats = Health.for(owned)
      from = (CHART_DAYS - 1).days.ago.utc
      days = DailyUsage.by_key(owned, from)
      endpoints = EndpointSummary.new(@guardian, from).by_key(owned)
      summary = ErrorSummary.new(@guardian, from)
      problems = summary.by_key(owned)
      yearly = YearlyUsage.new(owned)
      apis = Api.all.index_by(&:azure_id)

      owned
        .map do |key|
          key_json(key, stats[key.id], apis).merge(
            days: days[key.id],
            years: serialize(yearly.for(key), YearlyUsageSerializer),
            endpoints: endpoints[key.id] || [],
            problems: problems[key.id] || [],
            problems_known_from: summary.known_from,
            first_call: (reference.first_call(key) if stats[key.id].status == "never_used"),
          )
        end
        .sort_by { |key| [key[:status] == "suspended" ? 1 : 0, -key[:calls], key[:name].downcase] }
    end

    def key_json(key, stats, apis)
      {
        id: key.id,
        name: key.name,
        reference: key.azure_id,
        organisation: key.organisation,
        purpose: key.purpose,
        status: stats.status,
        active: key.active?,
        last_called_at: key.last_called_at,
        calls: stats.calls,
        rejected: stats.rejected,
        previous_calls: stats.previous_calls,
        average_ms: stats.average_ms,
        known_from: stats.known_from&.to_date,
        problem: stats.problem,
        allowance: stats.allowance,
        year: group? ? year(key, stats.known_from) : nil,
        needs_attention: Health::NEEDS_ATTENTION.include?(stats.status),
        api_problems: api_problems(key),
        **other_limits(key.plan),
        apis: apis_for(key, apis),
        replacing_since: key.replacing_since,
        leaked: stats.leaked,
        notice: notice(key),
        idle_check: idle_check(key),
        can_reveal: key.active? && @guardian.can_reveal_apim_key?(key),
        plan_request: plan_request(key),
        plans_to_request: plans_to_request(key),
      }
    end

    # So they can tell that it isn't something they've done
    def api_problems(key)
      @api_problems ||= ApiHealth.problems_by_key(owned)
      serialize(@api_problems[key.id] || [], ApiProblemSerializer, key: key)
    end

    # nil unless your team has done something about it, or asked them to
    def notice(key)
      return if !key.notice
      OwnerNoticeSerializer.new(key.notice, scope: @guardian, root: false).as_json
    end

    # nil unless your team has asked whether they still need it
    def idle_check(key)
      return if !key.idle_check
      IdleCheckSerializer.new(key.idle_check, scope: @guardian, root: false).as_json
    end

    # nil unless they're waiting for an answer
    def plan_request(key)
      return if !key.plan_request
      PlanRequestSerializer.new(key.plan_request, scope: @guardian, root: false).as_json
    end

    # Which plans they can ask your team to move it to
    def plans_to_request(key)
      return [] if !key.active? || !can_manage?

      @requestable ||= Plan.preload_api_names(Plan.requestable)
      serialize(key.could_move_to(@requestable), PlanSerializer)
    end

    # The ones that aren't in the allowance
    def other_limits(plan)
      return {} if !plan
      limits = { rate_calls: plan.rate_calls, rate_seconds: plan.rate_seconds }
      return limits if plan.quota_tracked?

      limits.merge(quota_calls: plan.quota_calls, quota_seconds: plan.quota_seconds)
    end

    # Contracts are often by the year, counted from when the key was created
    def year(key, known_from)
      return if !key.azure_created_at

      from, _to = SubscriptionYear.current_period(created_at: key.azure_created_at)
      from = [from, known_from].compact.max
      { calls: key.usages.daily.where(starts_at: from.utc.beginning_of_day..).calls, from: from }
    end

    def apis_for(key, apis)
      apis
        .values_at(*key.api_ids(apis.keys))
        .compact
        .map do |api|
          api.slice(:name, :base_url, :key_header, :version_header, :version_query).merge(
            path: DiscourseApim.reference_path(api.azure_id),
          )
        end
    end

    def reference
      @reference ||= Reference.new(@guardian)
    end

    def serialize(items, serializer, **options)
      ActiveModel::ArraySerializer.new(
        items,
        each_serializer: serializer,
        root: false,
        **options,
      ).as_json
    end

    def plans
      return [] if !Sync.keys_synced_at || (group? ? !@guardian.is_admin? : !own?)

      plans = Plan.offered.where.not(azure_id: owned.map(&:plan_azure_id).compact).order(:name)
      plans = plans.where(self_service: true) if !group?
      serialize(Plan.preload_api_names(plans.to_a), PlanSerializer)
    end
  end
end
