# frozen_string_literal: true

module Jobs
  module DiscourseApim
    # Tells whoever has a key what your team has done about it. With a mailbox, it only emails that,
    # so that if an email fails, nobody gets another message.
    class MessageOwner < ::Jobs::Base
      def execute(args)
        key = ::DiscourseApim::Key.find_by(id: args[:key_id])
        return if !key&.owner

        notice = ::DiscourseApim::OwnerNotice.find_by(id: args[:notice_id])
        message = ::DiscourseApim::OwnerMessage.new(args[:about], key, notice:)
        return message.deliver if !args[:mailbox_id]

        mailbox = ::DiscourseApim::Recipient.find_by(id: args[:mailbox_id])
        message.email(mailbox) if mailbox&.entitled?
      end
    end
  end
end
