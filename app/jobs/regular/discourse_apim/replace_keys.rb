# frozen_string_literal: true

module Jobs
  module DiscourseApim
    # Replaces keys that nobody's used for a year
    class ReplaceKeys < ::Jobs::Base
      cluster_concurrency 1

      # If Azure stops answering, this is tried again later for the ones that are left
      def execute(args)
        user = User.find_by(id: args[:user_id])
        return if !user

        replaced = []
        args[:key_ids].each do |key_id|
          replaced << key_id if replace(key_id, args[:reason], user.guardian)
        end
      ensure
        if replaced.present?
          ::DiscourseApim::TeamNotice.replaced(replaced, by: user)
          ::DiscourseApim::Dashboard.publish_update
        end
      end

      private

      # Not if somebody's used it since your team chose to
      def replace(key_id, reason, guardian)
        options = { only_if_unused: true }
        ::DiscourseApim::Key::Replace.call(guardian:, params: { key_id:, reason: }, options:) do
          on_success { true }
          on_exceptions(::DiscourseApim::AzureApim::Error) { |error| raise error }
          on_failure { false }
        end
      end
    end
  end
end
