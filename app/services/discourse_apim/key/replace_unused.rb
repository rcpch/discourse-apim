# frozen_string_literal: true

module DiscourseApim
  # Replaces keys that nobody's used for a year, and their spares, in case somebody else has seen
  # them. Azure can't put an old key back, so this doesn't touch any that could be in use. It needs
  # a request to Azure for each, so it's done in the background.
  class Key::ReplaceUnused
    include Service::Base

    params do
      attribute :key_ids, :array
      attribute :reason, :string

      before_validation { self.reason = reason.to_s.strip }

      validates :key_ids, presence: true
      validates :reason, presence: true, length: { maximum: OwnerNotice::MAX_LENGTH }
    end

    policy :can_message_customers
    policy :usage_is_up_to_date, class_name: Key::Policy::UsageIsUpToDate
    model :keys
    step :replace_keys

    private

    def can_message_customers(guardian:)
      guardian.can_message_apim_customers?
    end

    # Leaves out any that have been used, or replaced, since they were chosen
    def fetch_keys(params:)
      keys = Key.where(id: params.key_ids).includes(:plan, :idle_check).order(:id)
      idle_keys = IdleKeys.new(keys)
      keys.select { |key| idle_keys.unused_for_a_year?(key) }
    end

    def replace_keys(keys:, params:, guardian:)
      Jobs.enqueue(
        Jobs::DiscourseApim::ReplaceKeys,
        user_id: guardian.user.id,
        key_ids: keys.map(&:id),
        reason: KeyGuard.on? ? KeyGuard.clean(params.reason) : params.reason,
      )
    end
  end
end
