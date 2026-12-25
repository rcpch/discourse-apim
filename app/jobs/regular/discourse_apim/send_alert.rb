# frozen_string_literal: true

module Jobs
  module DiscourseApim
    # Without a recipient it notifies everyone, with one it sends their email, so a
    # failed email is only retried for the person it was for
    class SendAlert < ::Jobs::Base
      def execute(args)
        alert = ::DiscourseApim::Alert.find_by(id: args[:alert_id])
        owner = alert&.key&.owner
        return if !owner

        if args[:recipient_id]
          recipient = ::DiscourseApim::Recipient.find_by(id: args[:recipient_id])
          return if !recipient&.entitled? || !recipient.can_be_emailed?

          message = ::DiscourseApim::Mailer.alert(recipient, alert)
          Email::Sender.new(message, :apim_alert, recipient.user).send
        else
          notify_everyone(alert, owner)
        end
      end

      private

      def notify_everyone(alert, owner)
        recipients = ::DiscourseApim::Recipient.everyone_for(owner).select(&:wants_alerts?)
        # Someone who posts a key is told straight away
        told = alert.details["user_id"]
        recipients.reject! { |recipient| told && recipient.user_id == told }

        recipients.each do |recipient|
          recipient.save! if recipient.new_record?

          if recipient.user
            Notification.create!(
              notification_type: Notification.types[:discourse_apim_alert],
              user_id: recipient.user_id,
              high_priority: true,
              data: {
                kind: alert.wording,
                key_name: alert.key.name,
                path: ::DiscourseApim.owner_path(owner),
              }.to_json,
            )
          end

          ::Jobs.enqueue(SendAlert, alert_id: alert.id, recipient_id: recipient.id)
        end
      end
    end
  end
end
