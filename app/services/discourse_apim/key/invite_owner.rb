# frozen_string_literal: true

module DiscourseApim
  # Invites someone to join this site and have a key that its customer can't see yet. It's
  # theirs once they've joined, which is when GiveToInvitee runs.
  class Key::InviteOwner
    include Service::Base

    params do
      attribute :key_id, :integer
      attribute :email, :string
      attribute :message, :string

      before_validation do
        self.email = email.to_s.strip.downcase
        self.message = message.to_s.strip.presence
      end

      validates :key_id, presence: true
      validates :email, email: true
      validates :message, length: { maximum: 1000 }
    end

    policy :can_invite_owner
    model :key
    policy :customer_cannot_see_key
    policy :has_not_joined, class_name: Key::Policy::HasNotJoined

    transaction do
      only_if(:needs_different_invite) { step :withdraw_previous_invite }
      model :invite, :create_invite
      only_if(:not_emailed) { step :email_invite }
      step :wait_for_invitee
    end

    step :log

    private

    def can_invite_owner(guardian:)
      guardian.can_invite_apim_owner?
    end

    def fetch_key(params:)
      Key.find_by(id: params.key_id)
    end

    # If a group has it, people can be invited to that instead
    def customer_cannot_see_key(key:)
      !key.owner || (!key.group && EmailDomains.new.team_member?(key.user))
    end

    # Discourse only reuses one that the same person sent to the same address
    def needs_different_invite(key:, params:, guardian:)
      key.invited_email.present? &&
        [key.invited_email, key.invited_by_id] != [params.email, guardian.user.id]
    end

    def withdraw_previous_invite(key:, guardian:)
      Key::Action::WithdrawInvite.call(key:, guardian:)
    end

    def create_invite(params:, guardian:)
      invite = Invite.generate(guardian.user, email: params.email)
      # Discourse reuses one that hasn't run out, without changing its message
      invite.update(custom_message: params.message)
      invite
    end

    # The one it's reused was only made for its link
    def not_emailed(invite:)
      invite.emailed_status == Invite.emailed_status_types[:not_required]
    end

    def email_invite(invite:)
      invite.update_columns(emailed_status: Invite.emailed_status_types[:sending])
      invite.resend_invite
    end

    def wait_for_invitee(key:, params:, guardian:)
      key.update!(invited_email: params.email, invited_by: guardian.user, invited_at: Time.now)
    end

    def log(key:, guardian:)
      AuditLog.record("owner_invited", key, by: guardian.user)
    end
  end
end
