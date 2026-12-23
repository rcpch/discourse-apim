# frozen_string_literal: true

module DiscourseApim
  class DashboardController < BaseController
    skip_before_action :check_xhr, only: %i[page export]
    before_action :ensure_can_see_dashboard
    before_action :ensure_admin, only: %i[update_key update_plan]

    def page
      render "default/empty"
    end

    def index
      render json: Dashboard.new(guardian)
    end

    def export
      StaffActionLogger.new(current_user).log_custom("apim_customers_exported")
      send_csv("api-customers", Dashboard.new(guardian).csv_rows)
    end

    def refresh
      RateLimiter.new(nil, "apim-refresh", 6, 1.minute).performed!

      # The first time, carry straight on and fetch the history too
      job = Sync.last_synced_at ? ::Jobs::DiscourseApimRefresh : ::Jobs::DiscourseApimSync
      ::Jobs.enqueue(job)

      render json: success_json
    end

    def update_key
      key = Key.find(params[:id])

      if params.key?(:owner)
        owner = find_new_owner(params[:owner].to_s)
        return render_json_error(I18n.t("discourse_apim.errors.bad_owner")) if owner == false

        # Leaving it as it was isn't a choice, so carry on matching it by email address
        if owner != key.owner
          key.assign_attributes(group: nil, user: nil, assigned: owner.present?)
          owner.is_a?(Group) ? key.group = owner : key.user = owner
        end
      end

      if params.key?(:guide_calls_per_month)
        key.guide_calls_per_month = params[:guide_calls_per_month].presence
      end

      return render_json_error(key) if !key.save

      changes = key.saved_changes
      audit("key_assigned", key) if changes.key?("group_id") || changes.key?("user_id")
      if changes.key?("guide_calls_per_month")
        audit("guide_changed", key, guide_calls_per_month: key.guide_calls_per_month)
      end

      render json: Dashboard.new(guardian).row_for(key)
    end

    def update_plan
      plan = Plan.find(params[:id])
      plan.guide_calls_per_month = params[:guide_calls_per_month].presence if params.key?(
        :guide_calls_per_month,
      )
      plan.hidden = params[:hidden] if params.key?(:hidden)
      return render_json_error(plan) if !plan.save

      StaffActionLogger.new(current_user).log_custom(
        "apim_plan_changed",
        plan: plan.name,
        guide_calls_per_month: plan.guide_calls_per_month,
        hidden: plan.hidden,
      )
      render json: Dashboard.new(guardian)
    end

    private

    # nil for nobody, and false if it's not someone who can have a key
    def find_new_owner(name)
      return if name.blank?

      group = Group.find_by("LOWER(name) = ?", name.downcase)
      return false if group&.automatic

      group || User.real.find_by_username(name) || false
    end

    def ensure_can_see_dashboard
      raise Discourse::NotFound if !guardian.can_see_apim_dashboard?
    end
  end
end
