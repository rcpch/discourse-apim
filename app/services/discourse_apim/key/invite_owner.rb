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
      step :wait_for_invitee
    end

    step :email_invite
    step :log

    private

    def can_invite_owner(guardian:)
      guardian.can_invite_apim_owner?
    end

    def fetch_key(params:)
      Key.find_by(id: params.key_id)
    end

    def customer_cannot_see_key(key:)
      EmailDomains.new.needs_owner?(key)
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
      Key::Action::CreateInvite.call(email: params.email, message: params.message, guardian:)
    end

    def wait_for_invitee(key:, params:, guardian:)
      key.wait_for(params.email, invited_by: guardian.user)
    end

    def email_invite
      Jobs.enqueue(:process_bulk_invite_emails)
    end

    def log(key:, guardian:)
      AuditLog.record("owner_invited", key, by: guardian.user)
    end
  end
end
