# frozen_string_literal: true

module DiscourseApim
  # The service as a whole, and every customer in it
  class Dashboard
    CHART_DAYS = 30
    CHANNEL = "/apim/dashboard"

    PlanUsage =
      Struct.new(:plan, :keys) do
        def calls
          keys.sum(&:calls)
        end
      end

    alias read_attribute_for_serialization public_send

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

    def keys
      @keys ||= CustomerKey.for(Key.all, @guardian)
    end

    def days
      DailyUsage.new(Key.select(:id)).since(from)
    end

    def problems
      ErrorSummary.new(@guardian, from).all
    end

    # How often this person gets the team's report. nil if this site doesn't send any.
    def report
      Recipient.for_team(@guardian.user) if SiteSetting.discourse_apim_reports_enabled
    end

    def totals
      calls = keys.sum(&:calls)
      timed = keys.select(&:average_ms)

      {
        # nil if Azure's figures don't go back that far, rather than looking like there were none
        day_calls: (keys.sum { |key| key.stats.day_calls } if Sync.known?(24.hours.ago)),
        calls: calls,
        previous_calls: (keys.sum(&:previous_calls) if keys.all?(&:previous_calls)),
        rejected: keys.sum(&:rejected),
        active_keys: keys.count { |key| key.calls > 0 },
        keys: keys.size,
        average_ms: (timed.sum { |key| key.average_ms * key.calls } / calls if calls > 0),
      }
    end

    # Most calls first
    def plans
      by_plan = keys.group_by { |key| key.plan&.id }

      Plan
        .order(:name)
        .map { |plan| PlanUsage.new(plan, by_plan[plan.id] || []) }
        .sort_by { |usage| -usage.calls }
    end

    # Which keys can call each API. Ones on a plan can call whatever's in it. Leaves out any that
    # nobody can call.
    def apis
      plans = keys.filter_map(&:plan).uniq
      without_plan = keys.map(&:key).reject(&:plan_azure_id)

      Api
        .order(:name)
        .pluck(:azure_id, :name)
        .filter_map do |id, name|
          plan_ids = plans.select { |plan| plan.api_ids.include?(id) }.map(&:id)
          key_ids = without_plan.select { |key| [nil, id].include?(key.api_azure_id) }.map(&:id)
          { id:, name:, plan_ids:, key_ids: } if plan_ids.any? || key_ids.any?
        end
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
        replaced
        reference
      ]
      (ids ? CustomerKey.for(ids, @guardian) : keys)
        .sort_by { |key| [-key.calls, key.customer.downcase] }
        .map do |key|
          [
            key.customer,
            key.organisation || key.name_from_team,
            key.key.group&.name || key.key.user&.username,
            key.key.azure_contact,
            key.contact,
            key.purpose,
            I18n.t("discourse_apim.agreed.#{key.key.agreed || "unknown"}"),
            key.name,
            I18n.t("discourse_apim.status.#{key.status}"),
            key.calls,
            key.previous_calls,
            key.rejected,
            key.allowance&.used,
            key.allowance&.limit,
            key.last_called_at&.iso8601,
            key.key.azure_created_at&.iso8601,
            key.replaced_at&.iso8601,
            key.key.azure_id,
          ]
        end
        .unshift(header.map { |name| I18n.t("discourse_apim.csv.#{name}") })
    end

    private

    def from
      (CHART_DAYS - 1).days.ago
    end
  end
end
