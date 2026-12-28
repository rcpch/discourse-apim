# frozen_string_literal: true

module Jobs
  module DiscourseApim
    # Asks one customer to replace all of these keys. With a mailbox, it only emails that, so that
    # if an email fails, nobody gets another message.
    class AskForReplacement < ::Jobs::Base
      def execute(args)
        notices =
          ::DiscourseApim::OwnerNotice
            .open
            .where(id: args[:notice_ids])
            .includes(key: %i[plan api user group])
            .order(:id)
            .to_a
        owner = notices.first&.key&.owner
        return if !owner

        # In case your team has given one of them to somebody else since
        notices.select! { |notice| notice.key.owner == owner }
        message = ::DiscourseApim::ReplacementMessage.new(notices)
        return message.deliver if !args[:mailbox_id]

        mailbox = ::DiscourseApim::Recipient.find_by(id: args[:mailbox_id])
        message.email(mailbox) if mailbox&.entitled?
      end
    end
  end
end
