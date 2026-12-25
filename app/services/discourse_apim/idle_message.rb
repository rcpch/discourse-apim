# frozen_string_literal: true

module DiscourseApim
  # Asks a customer whether they still need the keys that they aren't using
  class IdleMessage < OwnerMessage
    # message is anything your team wants to add
    def self.enqueue(idle_checks, message)
      idle_check = idle_checks.first
      job = Jobs::DiscourseApim::AskIfNeeded
      args = { token: idle_check.token, message: }
      return Jobs.enqueue(job, **args) if idle_check.email

      enqueue_for(idle_check.key.owner, job, **args)
    end

    # They all have the same token, so the same owner or email address too
    def initialize(idle_checks, message)
      super("unused", idle_checks.first.key)
      @idle_checks = idle_checks
      @message = message
    end

    private

    # A paragraph for each key
    def what_happened
      @idle_checks
        .map(&:key)
        .map do |key|
          about = t("unused.about", key: key.name_with_apis)
          Joining.sentences(about, key.describe_last_call)
        end
    end

    def button
      wording("button")
    end

    def reason
      @message
    end

    def facts
      { date: TimeWindows.describe(@idle_checks.first.due_on), count: @idle_checks.size }
    end
  end
end
