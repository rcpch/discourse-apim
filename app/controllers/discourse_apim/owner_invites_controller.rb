# frozen_string_literal: true

module DiscourseApim
  # Invitations to have a key that its customer can't see yet
  class OwnerInvitesController < BaseController
    include Hijack

    before_action :ensure_can_see_dashboard

    def create
      Key::InviteOwner.call(service_params) do
        on_success { |key:| render_key(key, status: :created) }
        on_failed_contract { |contract| render_problem(contract) }
        on_failed_policy(:can_invite_owner) { raise Discourse::InvalidAccess }
        on_model_not_found(:key) { raise Discourse::NotFound }
        on_failed_policy(:customer_cannot_see_key) { render_problem(:has_owner) }
        on_failed_policy(:has_not_joined) { |policy| render_problem(policy.reason) }
        on_model_errors(:invite) { |invite| render_problem(invite) }
        # Such as when they've sent too many
        on_model_not_found(:invite) { |model| raise model.exception }
      end
    end

    # Lots of customers take a while, so this doesn't hold up anybody else's requests
    def bulk_create
      service_arg = service_params

      hijack do
        Key::BulkInviteOwners.call(service_arg) do
          on_success do |invitees:|
            keys = CustomerKey.for(invitees.flat_map(&:keys), guardian)
            render json: { keys: serialize_data(keys, CustomerKeySerializer) }, status: :created
          end
          on_failed_contract { |contract| render_problem(contract) }
          on_failed_policy(:can_invite_owners) { render json: failed_json, status: :forbidden }
          on_model_not_found(:invitees) { render_problem(:nobody_to_invite) }
          on_model_errors(:invite) do |invite, invitee:|
            reason = invite.errors.full_messages.first
            render_problem(
              I18n.t("discourse_apim.errors.cannot_invite", email: invitee.email, reason:),
            )
          end
          on_model_not_found(:invite) { |model| raise model.exception }
        end
      end
    end

    def destroy
      Key::CancelInvite.call(service_params) do
        on_success { |key:| render_key(key) }
        on_failed_contract { |contract| render_problem(contract) }
        on_failed_policy(:can_manage_keys) { raise Discourse::InvalidAccess }
        on_model_not_found(:key) { raise Discourse::NotFound }
      end
    end

    private

    def render_key(key, status: :ok)
      key = CustomerKey.for([key], guardian).sole
      render_serialized(key, CustomerKeySerializer, root: false, status:)
    end
  end
end
