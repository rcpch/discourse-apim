# frozen_string_literal: true

module DiscourseApim
  # Invites lots of customers at once, at the addresses we already have for them. Everyone gets
  # one invitation, however many keys are theirs. If any of them can't be invited, nobody is.
  class Key::BulkInviteOwners
    include Service::Base

    params do
      attribute :key_ids, :array
      attribute :message, :string

      before_validation { self.message = message.to_s.strip.presence }

      validates :key_ids, presence: true
      validates :message, length: { maximum: 1000 }
    end

    policy :can_invite_owners
    model :invitees

    transaction do
      # Keeps the last one, so that if it's not allowed we can say why
      each :invitees, persist: :invite do
        model :invite, :create_invite
        step :wait_for_invitee
        step :log
      end
    end

    step :email_invites

    private

    def can_invite_owners(guardian:)
      guardian.can_bulk_invite_apim_owners?
    end

    # Leaves out anyone who's joined, or been invited, since they were chosen
    def fetch_invitees(params:)
      keys = Key.where(id: params.key_ids).includes(:plan, :user, :group).order(:id)
      Invitees.new(keys).to_a
    end

    def create_invite(invitee:, params:, guardian:)
      Key::Action::CreateInvite.call(email: invitee.email, message: params.message, guardian:)
    end

    def wait_for_invitee(invitee:, guardian:)
      invitee.keys.each { |key| key.wait_for(invitee.email, invited_by: guardian.user) }
    end

    def log(invitee:, guardian:)
      invitee.keys.each { |key| AuditLog.record("owner_invited", key, by: guardian.user) }
    end

    def email_invites
      Jobs.enqueue(:process_bulk_invite_emails)
    end
  end
end
