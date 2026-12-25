# frozen_string_literal: true

module DiscourseApim
  # The service as a whole, and every customer in it
  class Dashboard
    CHART_DAYS = 30
    CHANNEL = "/apim/dashboard"

    # Tells open dashboards there's something new to show
    def self.publish_update
      tell_viewers(CHANNEL)
    end

    # Everyone who can see the dashboard, if they have the page open
    def self.tell_viewers(channel, **data)
      groups = [Group::AUTO_GROUPS[:admins], *SiteSetting.discourse_apim_dashboard_groups_map]
      MessageBus.publish(channel, data, group_ids: groups.uniq)
    end

    def initialize(guardian)
      @guardian = guardian
    end

    def as_json(*)
      {
        message_bus_last_id: MessageBus.last_id(CHANNEL),
        ready: Sync.keys_synced_at.present?,
        synced_at: Sync.last_synced_at,
        known_from: Sync.known_from&.to_date,
        error: Sync.last_error,
        logs_problem: (Sync.logs_problem if @guardian.is_admin?),
        widespread: AlertCheck.widespread,
        can_manage: @guardian.can_manage_apim?,
        can_change_settings: @guardian.is_admin?,
        bulk_invitation: bulk_invitation,
        totals: totals,
        days: DailyUsage.new(Key.select(:id)).since(from),
        problems: ErrorSummary.new(@guardian, from).all,
        keys: rows,
        plans: plans,
        apis: apis,
        to_contact: FollowUps.new(@guardian).to_contact.size,
        api_problems: ApiHealth.problem_count,
        report: report,
        assistant_address: McpTools.address_for(@guardian.user, McpTools::ListCustomers),
      }
    end

    # How often this person gets the team's report. nil if this site doesn't send any.
    def report
      return if !SiteSetting.discourse_apim_reports_enabled
      recipient = Recipient.for_team(@guardian.user)

      {
        choices: recipient.choices,
        frequency: recipient.current_choice,
        email: @guardian.user.email,
      }
    end

    def rows_for(keys)
      keys = with_details(Key.where(id: keys))
      make_rows(keys, Health.for(keys))
    end

    # For the keys with these IDs, or else for all of them
    def csv_rows(ids = nil)
      header = %w[
        customer
        organisation
        owner
        email
        contact
        purpose
        agreed
        plan
        status
        calls
        previous_calls
        rejected
        used
        limit
        last_call
        created
        reference
      ]
      (ids ? rows_for(ids) : rows)
        .sort_by { |row| [-row[:calls], row[:customer].downcase] }
        .map do |row|
          [
            row[:customer],
            row[:organisation] || row[:name_from_team],
            row[:owner]&.fetch(:name),
            row[:azure_email],
            row[:contact],
            row[:purpose],
            I18n.t("discourse_apim.agreed.#{row[:arrangement] || row[:plan_agreed] || "unknown"}"),
            row[:name],
            I18n.t("discourse_apim.status.#{row[:status]}"),
            row[:calls],
            row[:previous_calls],
            row[:rejected],
            row[:allowance]&.used,
            row[:allowance]&.limit,
            row[:last_called_at]&.iso8601,
            row[:created_at]&.iso8601,
            row[:reference],
          ]
        end
        .unshift(header.map { |name| I18n.t("discourse_apim.csv.#{name}") })
    end

    private

    def from
      (CHART_DAYS - 1).days.ago
    end

    def keys
      @keys ||= with_details(Key.all)
    end

    def with_details(keys)
      keys.includes(
        :plan,
        :api,
        :user,
        :group,
        open_notices: :user,
        idle_check: %i[user notice],
        plan_request: :created_by,
      ).to_a
    end

    def domains
      @domains ||= EmailDomains.new
    end

    def stats
      @stats ||= Health.for(keys)
    end

    def rows
      @rows ||= make_rows(keys, stats)
    end

    def make_rows(keys, stats)
      invitees = Invitees.new(keys, domains)
      idle_keys = IdleKeys.new(keys, domains) if @guardian.can_message_apim_customers?
      keys.map { |key| row(key, stats[key.id], invitees, idle_keys) }
    end

    def row(key, stats, invitees, idle_keys)
      {
        id: key.id,
        name: key.name,
        reference: key.azure_id,
        customer: key.customer,
        owner: owner(key),
        invited: (invited(key) if invitees.waiting?(key)),
        invite_email: invitees.email_for(key),
        unused: unused(key, idle_keys),
        idle_check: idle_check(key),
        plan_request: plan_request(key),
        state: key.state,
        notice: notice(key),
        replacing_since: key.replacing_since,
        azure_name: key.azure_user_name,
        azure_email: key.azure_contact,
        contact: key.contact,
        label: key.display_name,
        organisation: key.organisation,
        name_from_team: domains.name_from_team(key),
        purpose: key.purpose,
        arrangement: key.arrangement,
        plan_agreed: key.plan&.agreed,
        status: stats.status,
        needs_attention: Health::NEEDS_ATTENTION.include?(stats.status),
        problem: stats.problem,
        leaked: stats.leaked,
        guide_calls_per_month: key.guide_calls_per_month,
        plan_id: key.plan&.id,
        calls: stats.calls,
        previous_calls: stats.previous_calls,
        rejected: stats.rejected,
        average_ms: stats.average_ms,
        known_from: stats.known_from&.to_date,
        allowance: stats.allowance,
        last_called_at: key.last_called_at,
        created_at: key.azure_created_at,
      }
    end

    def owner(key)
      return if !key.owner

      {
        name: key.group&.name || key.user.username,
        is_group: key.group.present?,
        only_team: domains.only_team?(key.owner),
        path: DiscourseApim.owner_path(key.owner),
      }
    end

    # Whoever will own it once they've joined
    def invited(key)
      { email: key.invited_email, at: key.invited_at }
    end

    # nil unless this person could ask whether it's still needed
    def unused(key, idle_keys)
      since = idle_keys&.unused_since(key)
      { since:, contact: idle_keys.contact_for(key) } if since
    end

    # nil unless they have asked
    def idle_check(key)
      return if !key.idle_check
      IdleCheckSerializer.new(key.idle_check, scope: @guardian, root: false).as_json
    end

    # nil unless somebody's said why it's been turned off or needs replacing
    def notice(key)
      return if !key.notice
      OwnerNoticeSerializer.new(key.notice, scope: @guardian, root: false).as_json
    end

    # nil unless they're waiting for an answer
    def plan_request(key)
      return if !key.plan_request
      PlanRequestSerializer.new(key.plan_request, scope: @guardian, root: false).as_json
    end

    # For your team to start from when they invite lots of customers, in the language the rest
    # of the email will be in. nil if this person can't do that.
    def bulk_invitation
      return if !@guardian.can_bulk_invite_apim_owners?
      { message: I18n.t("discourse_apim.bulk_invitation", locale: SiteSetting.default_locale) }
    end

    def totals
      calls = rows.sum { |row| row[:calls] }
      timed = rows.select { |row| row[:average_ms] }

      {
        # nil if Azure's figures don't go back that far, rather than looking like there were none
        day_calls: Sync.known?(24.hours.ago) ? stats.values.sum(&:day_calls) : nil,
        calls: calls,
        previous_calls:
          rows.all? { |row| row[:previous_calls] } ? rows.sum { |row| row[:previous_calls] } : nil,
        rejected: rows.sum { |row| row[:rejected] },
        active_keys: rows.count { |row| row[:calls] > 0 },
        keys: rows.size,
        average_ms: calls.zero? ? nil : timed.sum { |row| row[:average_ms] * row[:calls] } / calls,
      }
    end

    def plans
      by_plan = keys.group_by(&:plan_azure_id)

      Plan
        .order(:name)
        .map do |plan|
          plan_keys = by_plan[plan.azure_id] || []
          {
            id: plan.id,
            name: plan.name,
            self_service: plan.self_service,
            published: plan.published,
            hidden: plan.hidden,
            requestable: plan.requestable,
            quota_calls: plan.quota_calls,
            quota_seconds: plan.quota_seconds,
            quota_tracked: plan.quota_tracked?,
            guide_calls_per_month: plan.guide_calls_per_month,
            arrangement: plan.arrangement,
            agreed: plan.agreed,
            rate_calls: plan.rate_calls,
            rate_seconds: plan.rate_seconds,
            keys: plan_keys.size,
            calls: plan_keys.sum { |key| stats[key.id].calls },
          }
        end
        .sort_by { |plan| -plan[:calls] }
    end

    # Which keys can call each API. Ones on a plan can call whatever's in it. Leaves out any that
    # nobody can call.
    def apis
      plans = keys.filter_map(&:plan).uniq
      without_plan = keys.reject(&:plan_azure_id)

      Api
        .order(:name)
        .pluck(:azure_id, :name)
        .filter_map do |id, name|
          plan_ids = plans.select { |plan| plan.api_ids.include?(id) }.map(&:id)
          key_ids = without_plan.select { |key| [nil, id].include?(key.api_azure_id) }.map(&:id)
          { id:, name:, plan_ids:, key_ids: } if plan_ids.any? || key_ids.any?
        end
    end
  end
end
