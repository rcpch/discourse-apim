# frozen_string_literal: true

module DiscourseApim
  # Sends a group's reports to a shared mailbox too, once somebody there has agreed to it. Adding
  # one that hasn't agreed yet asks again.
  class Recipient::AddMailbox
    include Service::Base

    params do
      attribute :email, :string

      before_validation { self.email = email.to_s.strip.downcase }

      validates :email, presence: true
    end

    policy :can_manage_group
    policy :has_room
    model :mailbox, :find_or_create_mailbox
    only_if(:not_confirmed) { step :ask_to_confirm }

    private

    def can_manage_group(owner:, guardian:)
      owner.is_a?(Group) && guardian.can_manage_apim_owner?(owner)
    end

    def has_room(owner:, params:)
      mailboxes = Recipient.for_owner(owner).mailboxes
      mailboxes.exists?(email: params.email) || mailboxes.count < Recipient::MAX_MAILBOXES
    end

    def find_or_create_mailbox(owner:, params:, guardian:)
      Recipient
        .for_owner(owner)
        .create_with(
          frequency: SiteSetting.discourse_apim_default_report_frequency,
          invited_by_id: guardian.user.id,
        )
        .find_or_create_by(email: params.email)
    end

    def not_confirmed(mailbox:)
      !mailbox.confirmed_at
    end

    def ask_to_confirm(mailbox:)
      Jobs.enqueue(Jobs::DiscourseApim::SendMailboxConfirmation, recipient_id: mailbox.id)
    end
  end
end
