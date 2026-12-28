# frozen_string_literal: true

module DiscourseApim
  # Asks lots of customers at once to replace their keys by a date. Everyone gets one message,
  # however many of the keys are theirs. Nothing's turned off when the date passes.
  class Key::BulkAskForReplacement
    include Service::Base

    params do
      attribute :key_ids, :array
      attribute :due_on, :date
      attribute :reason, :string
      attribute :new_spare, :boolean, default: false

      before_validation { self.reason = reason.to_s.strip }

      validates :key_ids, presence: true
      validates :due_on, comparison: { greater_than: -> { TimeWindows.today } }
      validates :reason, presence: true, length: { maximum: OwnerNotice::MAX_LENGTH }
    end

    policy :can_message_customers
    model :keys

    transaction do
      model :notices, :create_notices
      step :log
    end

    step :ask_customers

    private

    def can_message_customers(guardian:)
      guardian.can_message_apim_customers?
    end

    # Leaves out any that have been turned off, asked about or started since they were chosen
    def fetch_keys(params:, guardian:)
      CustomerKey.for(params.key_ids, guardian).select(&:can_ask_to_replace?).map(&:key)
    end

    def create_notices(keys:, params:, guardian:)
      keys.map do |key|
        key.notices.replacement_due.resolve
        key.notices.replacement_due.create!(
          due_on: params.due_on,
          reason: params.reason,
          new_spare: params.new_spare,
          user: guardian.user,
        )
      end
    end

    def log(notices:, guardian:)
      notices.each do |notice|
        AuditLog.record(
          "key_replacement_requested",
          notice.key,
          by: guardian.user,
          due_on: notice.due_on,
          reason: notice.reason,
        )
      end
    end

    def ask_customers(notices:)
      notices
        .group_by { |notice| notice.key.owner }
        .each_value { |theirs| ReplacementMessage.enqueue(theirs) }
    end
  end
end
