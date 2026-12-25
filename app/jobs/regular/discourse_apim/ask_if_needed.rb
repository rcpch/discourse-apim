# frozen_string_literal: true

module Jobs
  module DiscourseApim
    # Asks one customer whether they still need the keys that they aren't using. With a mailbox, it
    # only emails that, so that if an email fails, nobody gets another message.
    class AskIfNeeded < ::Jobs::Base
      def execute(args)
        idle_checks =
          ::DiscourseApim::IdleCheck.where(token: args[:token]).includes(:key).order(:id)
        idle_checks = idle_checks.select(&:waiting?)
        return if idle_checks.empty?

        message = ::DiscourseApim::IdleMessage.new(idle_checks, args[:message])
        return message.email_customer(idle_checks.first) if idle_checks.first.email
        return if !idle_checks.first.key.owner
        return message.deliver if !args[:mailbox_id]

        mailbox = ::DiscourseApim::Recipient.find_by(id: args[:mailbox_id])
        message.email(mailbox) if mailbox&.entitled?
      end
    end
  end
end
