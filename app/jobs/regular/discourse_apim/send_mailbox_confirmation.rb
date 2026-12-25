# frozen_string_literal: true

module ::Jobs
  class DiscourseApimSendMailboxConfirmation < ::Jobs::Base
    def execute(args)
      recipient = DiscourseApim::Recipient.mailboxes.find_by(id: args[:recipient_id])
      return if !recipient || recipient.confirmed_at || !recipient.owner

      Email::Sender.new(DiscourseApim::Mailer.confirm_mailbox(recipient), :apim_mailbox).send
    end
  end
end
