# frozen_string_literal: true

module DiscourseApim
  # Asks whoever has a key to replace it by a date. Doing it themselves means that nothing has to
  # stop working. Asking again changes the date and the reason.
  class Key::AskForReplacement
    include Service::Base

    params do
      attribute :key_id, :integer
      attribute :due_on, :date
      attribute :reason, :string
      attribute :new_spare, :boolean, default: false

      before_validation { self.reason = reason.to_s.strip }

      validates :key_id, presence: true
      validates :due_on, comparison: { greater_than: -> { TimeWindows.today } }
      validates :reason, presence: true, length: { maximum: OwnerNotice::MAX_LENGTH }
    end

    policy :can_manage_keys
    model :key
    policy :key_is_working
    policy :key_has_owner

    transaction do
      step :resolve_last_request
      model :notice, :create_notice
    end

    step :log
    step :tell_owner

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

    def key_has_owner(key:)
      key.owner.present?
    end

    def resolve_last_request(key:)
      key.notices.replacement_due.resolve
    end

    def create_notice(key:, params:, guardian:)
      key.notices.replacement_due.create(
        due_on: params.due_on,
        reason: params.reason,
        new_spare: params.new_spare,
        user: guardian.user,
      )
    end

    def log(key:, notice:, guardian:)
      AuditLog.record(
        "key_replacement_requested",
        key,
        by: guardian.user,
        due_on: notice.due_on,
        reason: notice.reason,
      )
    end

    def tell_owner(key:, notice:)
      OwnerMessage.enqueue("replacement_due", key, notice:)
    end
  end
end
