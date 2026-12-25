# frozen_string_literal: true

module DiscourseApim
  class DashboardController < BaseController
    skip_before_action :check_xhr, only: %i[page export]
    before_action :ensure_can_see_dashboard
    before_action(only: :refresh) { limit("refresh", 6, 1.minute, user: nil) }
    before_action(only: :example_report) { limit("example-report", 5, 1.hour) }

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
      ::Jobs.enqueue(::Jobs::DiscourseApim::Sync)

      head :no_content
    end

    def update_key
      Key::Update.call(service_params) do
        on_success { |key:| render json: Dashboard.new(guardian).rows_for([key]).sole }
        on_failed_contract { |contract| render_problem(contract) }
        on_failed_policy(:can_manage_keys) { raise Discourse::InvalidAccess }
        on_model_not_found(:key) { raise Discourse::NotFound }
        on_failed_policy(:owner_can_have_keys) { render_problem(:bad_owner) }
        on_model_errors(:key) { |key| render_problem(key) }
        on_failure { render json: failed_json, status: :unprocessable_entity }
      end
    end

    def update_plan
      Plan::Update.call(service_params) do
        on_success { render json: Dashboard.new(guardian) }
        on_failed_contract { |contract| render_problem(contract) }
        on_failed_policy(:can_manage_plans) { raise Discourse::InvalidAccess }
        on_model_not_found(:plan) { raise Discourse::NotFound }
        on_model_errors(:plan) { |plan| render_problem(plan) }
        on_failure { render json: failed_json, status: :unprocessable_entity }
      end
    end

    # Each person's choice about the team's report
    def update_report
      recipient = Recipient.for_team(current_user)
      recipient.update!(frequency: params.require(:frequency))
      render json: { report: Dashboard.new(guardian).report }
    end

    def example_report
      recipient = Recipient.for_team(current_user)
      recipient.save! if recipient.new_record?
      recipient.send_team_report(recipient.report_frequency || "monthly")
      head :no_content
    end
  end
end
