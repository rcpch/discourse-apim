# frozen_string_literal: true

module DiscourseApim
  # Asking customers whether they still need keys that nobody's using, and their answers
  class IdleChecksController < BaseController
    before_action :ensure_can_see_dashboard, except: :update

    def create
      Key::AskIfNeeded.call(service_params) do
        on_success do |idle_checks:|
          keys = CustomerKey.for(idle_checks.map(&:key_id), guardian)
          render json: { keys: serialize_data(keys, CustomerKeySerializer) }, status: :created
        end
        on_failed_contract { |contract| render_problem(contract) }
        on_failed_policy(:can_message_customers) { raise Discourse::InvalidAccess }
        on_failed_policy(:usage_is_up_to_date) { |policy| render_problem(policy.reason) }
        on_model_not_found(:holders) { render_problem(:nobody_to_ask_about_unused) }
        on_failure { render json: failed_json, status: :unprocessable_entity }
      end
    end

    # What its owner says
    def update
      service = params.require(:needed) == "false" ? Key::Retire : Key::Keep
      service.call(service_params) do
        on_success { render json: success_json }
        on_failed_contract { |contract| render_problem(contract) }
        on_model_not_found(:idle_check) { raise Discourse::NotFound }
        on_failed_policy(:can_answer) { raise Discourse::NotFound }
        on_failed_policy(:can_still_answer) { render_problem(:nothing_to_answer) }
        on_failed_policy(:still_waiting) { render_problem(:nothing_to_answer) }
        on_exceptions(AzureApim::Error) { |error| raise error }
        on_failure { render json: failed_json, status: :unprocessable_entity }
      end
    end

    def retire_unanswered
      Key::RetireUnanswered.call(service_params) do
        on_success { |keys:| render json: { keys: keys.size }, status: :accepted }
        on_failed_contract { |contract| render_problem(contract) }
        on_failed_policy(:can_manage_keys) { raise Discourse::InvalidAccess }
        on_failed_policy(:usage_is_up_to_date) { |policy| render_problem(policy.reason) }
        on_model_not_found(:keys) { render_problem(:all_answered) }
      end
    end
  end
end
