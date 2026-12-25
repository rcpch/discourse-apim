# frozen_string_literal: true

module DiscourseApim
  # Turns off a key that nobody's using, because its owner has said that they don't need it, or
  # hasn't answered. They're told how to turn it back on.
  class Key::Retire
    include Service::Base

    params do
      attribute :key_id, :integer
      # From the link they were emailed
      attribute :token, :string

      validates :key_id, presence: true
    end

    options { attribute :unanswered, :boolean, default: false }

    model :idle_check
    policy :can_answer
    policy :still_waiting
    only_if(:unanswered) { policy :usage_is_up_to_date, class_name: Key::Policy::UsageIsUpToDate }
    model :key
    model :outcome

    try(AzureApim::Error) { step :turn_off_in_azure }

    transaction do
      step :turn_off_here
      model :notice, :create_notice
      step :resolve_idle_check
    end

    step :log
    step :tell_owner
    only_if(:declined) { step :tell_team }

    private

    def fetch_idle_check(params:)
      IdleCheck.to_answer(params.key_id, params.token)
    end

    def can_answer(idle_check:, params:, guardian:)
      params.token.present? || guardian.can_answer_for_apim_key?(idle_check.key)
    end

    def still_waiting(idle_check:, options:)
      options.unanswered ? idle_check.overdue? : idle_check.waiting?
    end

    def unanswered(options:)
      options.unanswered
    end

    def fetch_key(idle_check:)
      idle_check.key
    end

    def fetch_outcome(options:)
      options.unanswered ? "unanswered" : "declined"
    end

    def turn_off_in_azure(key:)
      AzureApim.instance.change_subscription_state(sid: key.azure_id, state: "suspended")
    end

    def turn_off_here(key:)
      key.update!(state: "suspended", state_changed_at: Time.now)
    end

    # Its owner and your team both see this
    def create_notice(key:, idle_check:, outcome:, guardian:)
      reason =
        I18n.with_locale(SiteSetting.default_locale) do
          I18n.t(
            "discourse_apim.unused.reason.#{outcome}",
            date: TimeWindows.describe(idle_check.due_on),
          )
        end
      key.notices.suspended.create(reason:, user: guardian.user || Discourse.system_user)
    end

    def resolve_idle_check(idle_check:, notice:, outcome:)
      idle_check.resolve(outcome, notice:)
    end

    def log(key:, notice:)
      AuditLog.record("key_suspended", key, by: notice.user, reason: notice.reason)
    end

    # In a group, somebody else might still need it. If they were asked by email, somebody could
    # have joined to have it since.
    def tell_owner(key:, idle_check:, notice:)
      OwnerMessage.enqueue("retired", key, notice:)
      return if !idle_check.email

      Jobs.enqueue(Jobs::DiscourseApim::EmailRetired, idle_check_id: idle_check.id)
    end

    def declined(outcome:)
      outcome == "declined"
    end

    def tell_team(key:, guardian:)
      TeamNotice.tell("not_needed", key, by: guardian.user)
    end
  end
end
