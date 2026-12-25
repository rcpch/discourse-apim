# frozen_string_literal: true

module DiscourseApim
  # Invitations to have a key that its customer can't see yet
  class OwnerInvitesController < BaseController
    include Hijack

    before_action :ensure_can_see_dashboard

    def create
      Key::InviteOwner.call(service_params) do
        on_success { |key:| render json: row(key), status: :created }
        on_failed_contract { |contract| render_problem(contract) }
        on_failed_policy(:can_invite_owner) { raise Discourse::InvalidAccess }
        on_model_not_found(:key) { raise Discourse::NotFound }
        on_failed_policy(:customer_cannot_see_key) do
          render_problem(I18n.t("discourse_apim.errors.has_owner"))
        end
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
            keys = Dashboard.new(guardian).rows_for(invitees.flat_map(&:keys))
            render json: { keys: }, status: :created
          end
          on_failed_contract { |contract| render_problem(contract) }
          on_failed_policy(:can_invite_owners) { render json: failed_json, status: :forbidden }
          on_model_not_found(:invitees) do
            render_problem(I18n.t("discourse_apim.errors.nobody_to_invite"))
          end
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
        on_success { |key:| render json: row(key) }
        on_failed_contract { |contract| render_problem(contract) }
        on_failed_policy(:can_manage_keys) { raise Discourse::InvalidAccess }
        on_model_not_found(:key) { raise Discourse::NotFound }
      end
    end

    private

    # These appear beside the address they've typed, so don't need "An error occurred" as well
    def render_problem(problem)
      render_json_error(problem, skip_error_prefix: true)
    end

    def row(key)
      Dashboard.new(guardian).rows_for([key]).sole
    end
  end
end
