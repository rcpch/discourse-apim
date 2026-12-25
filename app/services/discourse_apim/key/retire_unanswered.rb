# frozen_string_literal: true

module DiscourseApim
  # Turns off keys that nobody's using, where nobody's said that they're still needed by the date
  # your team gave. That needs a request to Azure for each, so it's done in the background.
  class Key::RetireUnanswered
    include Service::Base

    params do
      attribute :key_ids, :array
      validates :key_ids, presence: true
    end

    policy :can_manage_keys
    policy :usage_is_up_to_date, class_name: Key::Policy::UsageIsUpToDate
    model :keys
    step :retire_keys

    private

    def can_manage_keys(guardian:)
      guardian.can_manage_apim?
    end

    # Leaves out any that they've answered about since they were chosen
    def fetch_keys(params:)
      Key.where(id: params.key_ids).includes(:idle_check).select { |key| key.idle_check&.overdue? }
    end

    def retire_keys(keys:, guardian:)
      Jobs.enqueue(
        Jobs::DiscourseApim::RetireKeys,
        user_id: guardian.user.id,
        key_ids: keys.map(&:id),
      )
    end
  end
end
