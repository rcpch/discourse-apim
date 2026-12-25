# frozen_string_literal: true

module DiscourseApim
  # Turns a key back on, whether it was turned off here or in Azure. It's still the same key.
  class Key::Reactivate
    include Service::Base

    params do
      attribute :key_id, :integer
      validates :key_id, presence: true
    end

    policy :can_manage_keys
    model :key
    policy :key_is_suspended

    try(AzureApim::Error) { step :reactivate_in_azure }

    transaction do
      only_if(:turned_off_as_unused) { step :keep }
      step :reactivate_here
      step :resolve_notice
    end

    step :log
    step :tell_owner
    step :tell_team

    private

    def can_manage_keys(guardian:)
      guardian.can_manage_apim?
    end

    def fetch_key(params:)
      Key.find_by(id: params.key_id)
    end

    # Azure has other reasons for a key not to work, such as waiting for somebody to approve it
    def key_is_suspended(key:)
      key.state == "suspended"
    end

    def reactivate_in_azure(key:)
      AzureApim.instance.change_subscription_state(sid: key.azure_id, state: "active")
    end

    def turned_off_as_unused(key:)
      key.idle_check&.turned_off?
    end

    # It must be needed after all, so this stops your team asking again too soon
    def keep(key:)
      key.idle_check.resolve("kept")
    end

    def reactivate_here(key:)
      key.update!(state: "active", state_changed_at: Time.now)
    end

    def resolve_notice(key:)
      key.notices.suspended.resolve
    end

    def log(key:, guardian:)
      AuditLog.record("key_reactivated", key, by: guardian.user)
    end

    def tell_owner(key:)
      OwnerMessage.enqueue("reactivated", key)
    end

    def tell_team(key:, guardian:)
      TeamNotice.tell("reactivated_by", key, by: guardian.user)
    end
  end
end
