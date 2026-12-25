# frozen_string_literal: true

module DiscourseApim
  # Messages from your team to several customers at once
  class MessagesController < BaseController
    before_action :ensure_can_see_dashboard

    # Who there is to write to, and how
    def new
      contacts = ContactList.new(params.require(:key_ids).split(","), guardian)
      render_serialized(contacts, ContactListSerializer, root: false)
    end

    def create
      Key::MessageOwners.call(service_params) do
        on_success { |addressees:| render json: { sent: addressees.size }, status: :created }
        on_failed_contract { |contract| render_problem(contract) }
        on_failed_policy(:can_message_customers) { raise Discourse::InvalidAccess }
        on_model_not_found(:addressees) do
          render_problem(I18n.t("discourse_apim.errors.nobody_to_message"))
        end
        on_failed_policy(:message_is_acceptable) { |policy| render_problem(policy.reason) }
      end
    end

    private

    # These appear above what they've written, so don't need "An error occurred" as well
    def render_problem(problem)
      render_json_error(problem, skip_error_prefix: true)
    end
  end
end
