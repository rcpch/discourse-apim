# frozen_string_literal: true

module DiscourseApim
  # Getting lots of customers' keys replaced at once
  class ReplacementsController < BaseController
    before_action :ensure_can_see_dashboard

    def ask
      Key::BulkAskForReplacement.call(service_params) do
        on_success do |keys:|
          keys = CustomerKey.for(keys.map(&:id), guardian)
          render json: { keys: serialize_data(keys, CustomerKeySerializer) }, status: :created
        end
        on_failed_contract { |contract| render_problem(contract) }
        on_failed_policy(:can_message_customers) { raise Discourse::InvalidAccess }
        on_model_not_found(:keys) { render_problem(:nobody_to_ask_to_replace) }
        on_failure { render json: failed_json, status: :unprocessable_entity }
      end
    end

    def replace_unused
      Key::ReplaceUnused.call(service_params) do
        on_success { |keys:| render json: { keys: keys.size }, status: :accepted }
        on_failed_contract { |contract| render_problem(contract) }
        on_failed_policy(:can_message_customers) { raise Discourse::InvalidAccess }
        on_failed_policy(:usage_is_up_to_date) { |policy| render_problem(policy.reason) }
        on_model_not_found(:keys) { render_problem(:all_used_or_replaced) }
      end
    end
  end
end
