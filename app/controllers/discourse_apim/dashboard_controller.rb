# frozen_string_literal: true

module DiscourseApim
  class DashboardController < BaseController
    skip_before_action :check_xhr, only: %i[page export]
    before_action :ensure_can_see_dashboard
    before_action :ensure_can_manage, only: %i[update_key update_plan]

    def page
      render "default/empty"
    end

    def index
      render json: Dashboard.new(guardian)
    end

    def export
      StaffActionLogger.new(current_user).log_custom("apim_customers_exported")
      ids = params[:ids].to_s.split(",") if params.key?(:ids)
      send_csv("api-customers", Dashboard.new(guardian).csv_rows(ids))
    end

    def refresh
      RateLimiter.new(nil, "apim-refresh", 6, 1.minute).performed!
      ::Jobs.enqueue(::Jobs::DiscourseApimSync)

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

      %i[guide_calls_per_month arrangement organisation purpose contact].each do |name|
        key[name] = params[name].to_s.strip.presence if params.key?(name)
      end

      return render_json_error(key) if key.invalid?

      # Saving it forgets who was invited
      Key::Action::WithdrawInvite.call(key:, guardian:) if key.owner_changing?
      key.save!

      changes = key.saved_changes
      audit("key_assigned", key) if changes.key?("group_id") || changes.key?("user_id")
      if changes.key?("guide_calls_per_month")
        audit("guide_changed", key, guide_calls_per_month: key.guide_calls_per_month)
      end
      audit("arrangement_changed", key, arrangement: key.arrangement) if changes.key?("arrangement")

      render json: Dashboard.new(guardian).rows_for([key]).sole
    end

    def update_plan
      plan = Plan.find(params[:id])
      plan.guide_calls_per_month = params[:guide_calls_per_month].presence if params.key?(
        :guide_calls_per_month,
      )
      plan.arrangement = params[:arrangement].presence if params.key?(:arrangement)
      %i[hidden requestable].each { |name| plan[name] = params[name] if params.key?(name) }
      return render_json_error(plan) if !plan.save

      StaffActionLogger.new(current_user).log_custom(
        "apim_plan_changed",
        plan: plan.name,
        guide_calls_per_month: plan.guide_calls_per_month,
        arrangement: plan.arrangement,
        hidden: plan.hidden,
        requestable: plan.requestable,
      )
      render json: Dashboard.new(guardian)
    end

    # Each person's choice about the team's report
    def update_report
      recipient = Recipient.for_team(current_user)
      recipient.update!(frequency: params.require(:frequency))
      render json: { report: Dashboard.new(guardian).report }
    end

    def example_report
      RateLimiter.new(current_user, "apim-example-report", 5, 1.hour).performed!

      recipient = Recipient.for_team(current_user)
      recipient.save! if recipient.new_record?
      recipient.send_team_report(recipient.report_frequency || "monthly")
      render json: success_json
    end

    private

    # nil for nobody, and false if it's not someone who can have a key
    def find_new_owner(name)
      return if name.blank?

      group = Group.find_by("LOWER(name) = ?", name.downcase)
      return false if group&.automatic

      group || User.real.find_by_username(name) || false
    end

    def ensure_can_manage
      raise Discourse::InvalidAccess if !guardian.can_manage_apim?
    end
  end
end
