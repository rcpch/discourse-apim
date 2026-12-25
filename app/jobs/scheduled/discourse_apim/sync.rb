# frozen_string_literal: true

module Jobs
  module DiscourseApim
    class Sync < ::Jobs::Scheduled
      every 10.minutes
      cluster_concurrency 1

      def execute(_args)
        return if !::DiscourseApim.configured?

        ::DiscourseApim::Recipient.delete_orphans
        return if !::DiscourseApim::Sync.run

        ::DiscourseApim::Fingerprints.new.update if SiteSetting.discourse_apim_remove_posted_keys
        ::DiscourseApim::AlertCheck.new.run.each(&:deliver)
        ::DiscourseApim::TeamNotice.api_problems

        if SiteSetting.discourse_apim_compare_callers
          ::DiscourseApim::Match.update_from_azure
        else
          ::DiscourseApim::Match.forget
        end

        ::DiscourseApim::Usage
          .hourly
          .where(starts_at: ...::DiscourseApim::Usage::HOURLY_RETENTION.ago.beginning_of_hour)
          .delete_all
        [::DiscourseApim::CallError, ::DiscourseApim::EndpointUsage].each do |model|
          model.where(starts_at: ...model::RETENTION.ago.beginning_of_day).delete_all
        end
      end
    end
  end
end
