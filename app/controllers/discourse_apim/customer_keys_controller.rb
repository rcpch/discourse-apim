# frozen_string_literal: true

module DiscourseApim
  # What your team can do to a customer's key, whether or not they've been asked to
  class CustomerKeysController < BaseController
    before_action :ensure_can_see_dashboard

    def suspend
      change(Key::Suspend)
    end

    def reactivate
      change(Key::Reactivate)
    end

    def replace
      change(Key::Replace)
    end

    def ask_for_replacement
      change(Key::AskForReplacement)
    end

    def stop_asking_for_replacement
      change(Key::StopAskingForReplacement)
    end

    private

    # Somebody else could have done something about it since they opened it
    def change(service)
      service.call(service_params) do
        on_success { |key:| render json: Dashboard.new(guardian).rows_for([key]).sole }
        on_failed_contract { |contract| render_problem(contract) }
        on_failed_policy(:can_manage_keys) { raise Discourse::InvalidAccess }
        on_model_not_found(:key) { raise Discourse::NotFound }
        on_failed_policy(:key_is_working) { render_problem(:already_off) }
        on_failed_policy(:key_is_suspended) { render_problem(:already_on) }
        on_failed_policy(:key_has_owner) { render_problem(:nobody_to_ask) }
        on_model_not_found(:replacement_request) { render_problem(:not_asked) }
        on_exceptions(AzureAPIMError) { |error| raise error }
        on_failure { render json: failed_json, status: :unprocessable_entity }
      end
    end
  end
end
