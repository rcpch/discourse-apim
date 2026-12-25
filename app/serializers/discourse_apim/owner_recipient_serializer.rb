# frozen_string_literal: true

module DiscourseApim
  # The same for the reports about one person's or group's keys
  class OwnerRecipientSerializer < RecipientSerializer
    attributes :go_live_until, :is_member

    has_many :mailboxes, serializer: MailboxSerializer, embed: :objects

    def go_live_until
      object.go_live_until if object.go_live_watch?
    end

    # Rather than an admin looking at somebody else's
    def is_member
      object.member?
    end

    def mailboxes
      Recipient.for_owner(object.owner).mailboxes.order(:email)
    end
  end
end
