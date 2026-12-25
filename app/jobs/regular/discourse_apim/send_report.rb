# frozen_string_literal: true

module Jobs
  module DiscourseApim
    class SendReport < ::Jobs::Base
      def execute(args)
        recipient = ::DiscourseApim::Recipient.find_by(id: args[:recipient_id])
        return if !recipient&.entitled? || !recipient.can_be_emailed?

        period =
          ::DiscourseApim::TimeWindows.latest(args[:frequency], today: Date.iso8601(args[:today]))
        return recipient.send_team_report(args[:frequency], period) if recipient.team?

        report = ::DiscourseApim::Report.new(recipient.owner, args[:frequency], period)

        if report.calls.zero? && args[:frequency] != "daily"
          # Say so once, then stay quiet until it's used again
          return if report.previous_calls.to_i.zero? || recipient.idle_notice_at
          # If it's been turned off, they couldn't have
          return if report.lines.none? { |line| line.key.active? }
          recipient.update!(idle_notice_at: Time.now)
        elsif recipient.idle_notice_at
          recipient.update!(idle_notice_at: nil)
        end

        message = ::DiscourseApim::Mailer.report(recipient, report)
        Email::Sender.new(message, :apim_report, recipient.user).send
      end
    end
  end
end
