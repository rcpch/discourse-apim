# frozen_string_literal: true

module Jobs
  module DiscourseApim
    # Reads every key from Azure again, for somebody who's looking for one we don't recognise
    class CheckKeys < ::Jobs::Base
      cluster_concurrency 1

      def execute(_args)
        return if !::DiscourseApim.configured?

        worked = ::DiscourseApim::Fingerprints.new.update_all
        ::DiscourseApim::Dashboard.tell_viewers(::DiscourseApim::Fingerprints::CHANNEL, worked:)
      end
    end
  end
end
