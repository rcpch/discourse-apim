# frozen_string_literal: true

module DiscourseApim
  # For when somebody does still need a key that nobody's using. If it's been turned off because
  # they hadn't said so, this turns it back on.
  class Key::Keep
    include Service::Base

    params do
      attribute :key_id, :integer
      # From the link they were emailed
      attribute :token, :string

      validates :key_id, presence: true
    end

    model :idle_check
    policy :can_answer
    policy :can_still_answer
    model :key

    only_if(:turned_off) do
      try(AzureApim::Error) { step :turn_on_in_azure }

      step :turn_on_here
      step :log_turned_on
      step :tell_team
    end

    step :keep
    step :log

    private

    def fetch_idle_check(params:)
      IdleCheck.to_answer(params.key_id, params.token)
    end

    def can_answer(idle_check:, params:, guardian:)
      params.token.present? || guardian.can_answer_for_apim_key?(idle_check.key)
    end

    def can_still_answer(idle_check:)
      idle_check.waiting? || idle_check.turned_off?
    end

    def fetch_key(idle_check:)
      idle_check.key
    end

    def turned_off(idle_check:)
      idle_check.turned_off?
    end

    def turn_on_in_azure(key:)
      AzureApim.instance.change_subscription_state(sid: key.azure_id, state: "active")
    end

    def turn_on_here(key:)
      key.update!(state: "active", state_changed_at: Time.now)
      key.notices.suspended.resolve
    end

    def log_turned_on(key:, guardian:)
      AuditLog.record("key_reactivated", key, by: guardian.user || Discourse.system_user)
    end

    def tell_team(key:, guardian:)
      TeamNotice.tell("still_needed", key, by: guardian.user)
    end

    def keep(idle_check:)
      idle_check.resolve("kept")
    end

    def log(key:, guardian:)
      AuditLog.record("key_still_needed", key, by: guardian.user || Discourse.system_user)
    end
  end
end
