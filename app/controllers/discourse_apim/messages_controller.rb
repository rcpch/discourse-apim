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
        on_model_not_found(:addressees) { render_problem(:nobody_to_message) }
        on_failed_policy(:message_is_acceptable) { |policy| render_problem(policy.reason) }
      end
    end
  end
end
