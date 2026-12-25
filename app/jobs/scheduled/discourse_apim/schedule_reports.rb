# frozen_string_literal: true

module Jobs
  module DiscourseApim
    class ScheduleReports < ::Jobs::Scheduled
      every 1.hour
      cluster_concurrency 1

      SEND_FROM_HOUR = 8

      # How many days late a report can be, eg. if reports were off or Azure was
      # down. Any later and it's better to wait for the next one.
      GRACE_DAYS = { "daily" => 0, "weekly" => 2, "monthly" => 5 }

      def execute(_args)
        return if !SiteSetting.discourse_apim_reports_enabled || !::DiscourseApim.configured?
        return if SiteSetting.disable_emails == "yes" || !::DiscourseApim::Sync.up_to_date?
        return if ::DiscourseApim::TimeWindows.zone.now.hour < SEND_FROM_HOUR

        today = ::DiscourseApim::TimeWindows.today
        synced_at = ::DiscourseApim::Sync.last_synced_at
        silent = ::DiscourseApim::AlertCheck.silent?

        recipients.each do |recipient|
          frequency = recipient.report_frequency(today)
          next if !frequency || !recipient.can_be_emailed?

          period = ::DiscourseApim::TimeWindows.latest(frequency, today: today)
          next if today < period.due_on || today > period.due_on + GRACE_DAYS[frequency]
          next if synced_at < (period.to + 1).in_time_zone("UTC")
          next if !::DiscourseApim::Sync.known?(period.from.in_time_zone("UTC"))
          # Rather than tell everyone they've stopped. In a launch, no calls is news.
          next if silent && frequency != "daily"

          send_once(recipient, frequency, period)
        end
      end

      private

      def recipients
        keys = ::DiscourseApim::Key.all
        owners =
          User.where(id: keys.where.not(user_id: nil).select(:user_id)).to_a +
            Group.where(id: keys.where.not(group_id: nil).select(:group_id)).to_a

        ::DiscourseApim::Recipient.everyone_for(*owners) +
          ::DiscourseApim::Recipient.everyone_on_team
      end

      def send_once(recipient, frequency, period)
        return if recipient.last_period == period.key
        recipient.save! if recipient.new_record?

        claimed =
          ::DiscourseApim::Recipient
            .where(id: recipient.id)
            .where("last_period IS DISTINCT FROM ?", period.key)
            .update_all(last_period: period.key)
        return if claimed.zero?

        ::Jobs.enqueue(
          SendReport,
          recipient_id: recipient.id,
          frequency: frequency,
          today: ::DiscourseApim::TimeWindows.today.iso8601,
        )
      end
    end
  end
end
