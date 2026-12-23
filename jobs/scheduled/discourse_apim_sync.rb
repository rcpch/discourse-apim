# frozen_string_literal: true

module ::Jobs
  class DiscourseApimSync < ::Jobs::Scheduled
    every 10.minutes
    cluster_concurrency 1

    def execute(_args)
      return if !DiscourseApim.configured?

      DiscourseApim::Recipient.delete_orphans
      return if !DiscourseApim::Sync.run

      DiscourseApim::AlertCheck.new.run.each do |alert|
        if SiteSetting.discourse_apim_alerts_enabled && alert.key.owner
          ::Jobs.enqueue(:discourse_apim_send_alert, alert_id: alert.id)
        end
      end

      DiscourseApim::Usage
        .hourly
        .where(starts_at: ...DiscourseApim::Usage::HOURLY_RETENTION.ago.beginning_of_hour)
        .delete_all
      DiscourseApim::CallError.where(
        starts_at: ...DiscourseApim::CallError::RETENTION.ago.beginning_of_day,
      ).delete_all
    end
  end
end
