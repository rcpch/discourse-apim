# frozen_string_literal: true

module DiscourseApim
  # Asks a customer to replace all of these keys, which are theirs
  class ReplacementMessage < OwnerMessage
    def self.enqueue(notices)
      enqueue_for(
        notices.first.key.owner,
        Jobs::DiscourseApim::AskForReplacement,
        notice_ids: notices.map(&:id),
      )
    end

    # They were all asked for together, so have the same date and reason
    def initialize(notices)
      super("replacement_due", notices.first.key, notice: notices.first)
      @notices = notices
    end

    private

    def facts
      names = @notices.map { |notice| notice.key.name }.uniq
      { **super, key: names.to_sentence, count: @notices.size }
    end
  end
end
