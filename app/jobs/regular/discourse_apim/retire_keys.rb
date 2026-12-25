# frozen_string_literal: true

module Jobs
  module DiscourseApim
    # Turns off the keys of customers who haven't said that they still need them
    class RetireKeys < ::Jobs::Base
      cluster_concurrency 1

      # If Azure stops answering, this is tried again later for the ones that are left
      def execute(args)
        user = User.find_by(id: args[:user_id])
        return if !user

        retired = []
        args[:key_ids].each { |key_id| retired << key_id if retire(key_id, user.guardian) }
      ensure
        if retired.present?
          ::DiscourseApim::TeamNotice.retired(retired, by: user)
          ::DiscourseApim::Dashboard.publish_update
        end
      end

      private

      # Not if they've answered, or used it, since your team chose to
      def retire(key_id, guardian)
        options = { unanswered: true }
        ::DiscourseApim::Key::Retire.call(guardian:, params: { key_id: }, options:) do
          on_success { true }
          on_exceptions(::DiscourseApim::AzureApim::Error) { |error| raise error }
          on_failure { false }
        end
      end
    end
  end
end
