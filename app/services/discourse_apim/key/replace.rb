# frozen_string_literal: true

module DiscourseApim
  # Turns off the key that somebody's using and gives them a new one, without waiting for them.
  # That stops whatever uses it, so it's for when the old one isn't safe.
  class Key::Replace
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
    model :slots

    try(AzureApim::Error) { step :replace_in_azure }

    transaction do
      step :switch_to_new_one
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

    # The spare is about to be the one they use, and somebody could have seen it in Azure. If
    # they've started replacing the key themselves, they already have it.
    def fetch_slots(key:)
      key.replacing_since ? [key.active_slot] : [key.spare_slot, key.active_slot]
    end

    def replace_in_azure(key:, slots:)
      slots.each { |slot| AzureApim.instance.replace_key(sid: key.azure_id, slot:) }
    end

    def switch_to_new_one(key:, slots:)
      key.finish_replacing(slots)
    end

    def create_notice(key:, params:, guardian:)
      key.notices.replaced.create(reason: params.reason, user: guardian.user)
    end

    def log(key:, notice:, guardian:)
      AuditLog.record(
        "key_replaced",
        key,
        by: guardian.user,
        turned_off: key.spare_slot,
        reason: notice.reason,
      )
    end

    def tell_owner(key:, notice:)
      OwnerMessage.enqueue("replaced", key, notice:)
    end

    def tell_team(key:, guardian:)
      TeamNotice.tell("replaced_by", key, by: guardian.user)
    end
  end
end
