# frozen_string_literal: true

module DiscourseApim
  # Customers asking your team to move one of their keys to a different plan
  class PlanRequestsController < BaseController
    before_action :limit_requests, only: :create

    def create
      Key::RequestPlan.call(service_params) do
        on_success { render json: success_json, status: :created }
        on_failed_contract { |contract| render_json_error(contract) }
        on_model_not_found(:key) { raise Discourse::NotFound }
        on_failed_policy(:can_manage_key) { raise Discourse::NotFound }
        on_failed_policy(:key_is_working) { raise Discourse::InvalidAccess }
        on_failed_policy(:nothing_waiting) { render_problem("already_asked") }
        on_model_not_found(:plan) { render_problem("plan_not_offered") }
        on_failure { render json: failed_json, status: :unprocessable_entity }
      end
    end

    def destroy
      Key::WithdrawPlanRequest.call(service_params) do
        on_success { render json: success_json }
        on_failed_contract { |contract| render_json_error(contract) }
        on_model_not_found(:key) { raise Discourse::NotFound }
        on_failed_policy(:can_manage_key) { raise Discourse::NotFound }
        on_model_not_found(:plan_request) { render_problem("already_answered") }
        on_failure { render json: failed_json, status: :unprocessable_entity }
      end
    end

    private

    def limit_requests
      RateLimiter.new(current_user, "apim-ask-for-plan", 10, 1.hour).performed!
    end

    def render_problem(name)
      render_json_error(I18n.t("discourse_apim.errors.#{name}"), skip_error_prefix: true)
    end
  end
end
