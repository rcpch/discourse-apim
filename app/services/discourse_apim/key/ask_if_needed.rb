# frozen_string_literal: true

module DiscourseApim
  # Asks customers whether they still need keys that nobody's using. Nothing's turned off until
  # they say that they don't, or your team does it because they haven't answered.
  class Key::AskIfNeeded
    include Service::Base

    params do
      attribute :key_ids, :array
      attribute :due_on, :date
      attribute :message, :string

      before_validation { self.message = message.to_s.strip.presence }

      validates :key_ids, presence: true
      validates :due_on, comparison: { greater_than: -> { TimeWindows.today } }
      validates :message, length: { maximum: OwnerNotice::MAX_LENGTH }
    end

    policy :can_message_customers
    policy :usage_is_up_to_date, class_name: Key::Policy::UsageIsUpToDate
    model :holders

    transaction do
      model :idle_checks, :create_idle_checks
      step :log
    end

    step :ask_customers

    private

    def can_message_customers(guardian:)
      guardian.can_message_apim_customers?
    end

    # Leaves out any keys that have been used, or asked about, since they were chosen
    def fetch_holders(params:)
      keys = Key.where(id: params.key_ids).includes(:plan, :user, :group, :idle_check).order(:id)
      IdleKeys.new(keys).holders
    end

    # Everyone answers about all of their keys together
    def create_idle_checks(holders:, params:, guardian:)
      holders.flat_map do |holder|
        details = {
          token: SecureRandom.hex(32),
          email: holder.email,
          due_on: params.due_on,
          user: guardian.user,
        }
        holder.keys.map { |key| key.idle_checks.create!(details) }
      end
    end

    def log(idle_checks:, guardian:)
      idle_checks.each do |idle_check|
        AuditLog.record(
          "asked_if_key_needed",
          idle_check.key,
          by: guardian.user,
          due_on: idle_check.due_on,
        )
      end
    end

    def ask_customers(idle_checks:, params:)
      message = KeyGuard.on? ? KeyGuard.clean(params.message) : params.message
      idle_checks.group_by(&:token).each_value { |checks| IdleMessage.enqueue(checks, message) }
    end
  end
end
