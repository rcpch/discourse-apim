# frozen_string_literal: true

module DiscourseApim
  # Turns a key off in Azure, so that any calls made with it are rejected until somebody turns it
  # back on. Its owner is told why.
  class Key::Suspend
    include Service::Base

    params do
      attribute :key_id, :integer
      attribute :reason, :string

      before_validation { self.reason = reason.to_s.strip }

      validates :key_id, presence: true
      validates :reason, presence: true, length: { maximum: OwnerNotice::MAX_LENGTH }
    end

    policy :can_manage_keys
    model :key
    policy :key_is_working

    try(AzureApim::Error) { step :suspend_in_azure }

    transaction do
      step :suspend_here
      model :notice, :create_notice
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

    def key_is_working(key:)
      key.active?
    end

    def suspend_in_azure(key:)
      AzureApim.instance.change_subscription_state(sid: key.azure_id, state: "suspended")
    end

    def suspend_here(key:)
      key.update!(state: "suspended", state_changed_at: Time.now)
    end

    def create_notice(key:, params:, guardian:)
      key.notices.suspended.create(reason: params.reason, user: guardian.user)
    end

    def log(key:, notice:, guardian:)
      AuditLog.record("key_suspended", key, by: guardian.user, reason: notice.reason)
    end

    def tell_owner(key:, notice:)
      OwnerMessage.enqueue("suspended", key, notice:)
    end

    def tell_team(key:, guardian:)
      TeamNotice.tell("suspended_by", key, by: guardian.user)
    end
  end
end
