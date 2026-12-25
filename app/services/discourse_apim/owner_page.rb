# frozen_string_literal: true

module DiscourseApim
  # Everything on a person's or group's API keys page
  class OwnerPage
    CHART_DAYS = 30

    OwnedKey =
      Struct.new(
        :key,
        :stats,
        :days,
        :years,
        :endpoints,
        :problems,
        :problems_known_from,
        :api_problems,
        :apis,
        # Calls so far in its contract's year, which only groups have
        :year,
        :plans_to_request,
        # Something to send with it, if it's never been used
        :first_call,
        keyword_init: true,
      )

    alias read_attribute_for_serialization public_send

    attr_reader :owner

    def initialize(owner, guardian)
      @owner = owner
      @guardian = guardian
    end

    def group?
      owner.is_a?(Group)
    end

    def own?
      owner == @guardian.user
    end

    def can_manage?
      return @can_manage if defined?(@can_manage)
      @can_manage = @guardian.can_manage_apim_owner?(owner)
    end

    # Rather than an admin looking at somebody else's
    def member?
      return own? if !group?
      return @member if defined?(@member)
      @member = owner.group_users.exists?(user_id: @guardian.user.id)
    end

    # Working ones first, then the most calls
    def keys
      stats = Health.for(owned)
      from = (CHART_DAYS - 1).days.ago.utc
      days = DailyUsage.by_key(owned, from)
      endpoints = EndpointSummary.new(@guardian, from).by_key(owned)
      summary = ErrorSummary.new(@guardian, from)
      problems = summary.by_key(owned)
      yearly = YearlyUsage.new(owned)
      api_problems = ApiHealth.problems_by_key(owned)
      apis = Api.all.index_by(&:azure_id)

      owned
        .map do |key|
          OwnedKey.new(
            key:,
            stats: stats[key.id],
            days: days[key.id],
            years: yearly.for(key),
            endpoints: endpoints[key.id] || [],
            problems: problems[key.id] || [],
            problems_known_from: summary.known_from,
            api_problems: api_problems[key.id] || [],
            apis: apis.values_at(*key.api_ids(apis.keys)).compact,
            year: (year(key, stats[key.id].known_from) if group?),
            plans_to_request: plans_to_request(key),
            first_call: (reference.first_call(key) if stats[key.id].status == "never_used"),
          )
        end
        .sort_by do |owned|
          [owned.stats.status == "suspended" ? 1 : 0, -owned.stats.calls, owned.key.name.downcase]
        end
    end

    # Ones they could get a key for
    def plans
      return [] if !Sync.keys_synced_at || (group? ? !@guardian.is_admin? : !own?)

      plans = Plan.offered.where.not(azure_id: owned.map(&:plan_azure_id).compact).order(:name)
      plans = plans.where(self_service: true) if !group?
      Plan.preload_api_names(plans.to_a)
    end

    # How often this person hears about these keys. nil if there's nothing to choose.
    def reports
      return if (!group? && !own?) || Recipient.choices.one?
      Recipient.for_user(@guardian.user, owner)
    end

    private

    def owned
      @owned ||=
        Key
          .owned_by(owner)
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

    # Which ones they can ask your team to move it to
    def plans_to_request(key)
      return [] if !key.active? || !can_manage?

      @requestable ||= Plan.preload_api_names(Plan.requestable)
      key.could_move_to(@requestable)
    end

    # Contracts are often by the year, counted from when the key was created
    def year(key, known_from)
      return if !key.azure_created_at

      from, _to = SubscriptionYear.current_period(created_at: key.azure_created_at)
      from = [from, known_from].compact.max
      { calls: key.usages.daily.where(starts_at: from.utc.beginning_of_day..).calls, from: from }
    end

    def reference
      @reference ||= Reference.new(@guardian)
    end
  end
end
