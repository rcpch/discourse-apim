# frozen_string_literal: true

module DiscourseApim
  # Turns off somebody's old key, once they've been given the new one
  class Key::FinishReplacement
    include Service::Base

    params do
      attribute :key_id, :integer

      validates :key_id, presence: true
    end

    model :key
    policy :can_see_key
    policy :can_manage_key
    policy :key_is_working
    policy :has_new_one

    try(AzureApim::Error) { step :turn_off_old_one }

    step :switch_to_new_one
    step :log
    step :tell_team

    private

    def fetch_key(params:)
      Key.find_by(id: params.key_id)
    end

    def can_see_key(guardian:, key:)
      guardian.can_reveal_apim_key?(key)
    end

    def can_manage_key(guardian:, key:)
      guardian.can_manage_apim_owner?(key.owner)
    end

    def key_is_working(key:)
      key.active?
    end

    def has_new_one(key:)
      key.replacing_since.present?
    end

    def turn_off_old_one(key:)
      AzureApim.instance.replace_key(sid: key.azure_id, slot: key.active_slot)
    end

    def switch_to_new_one(key:)
      key.finish_replacing
    end

    def log(key:, guardian:)
      AuditLog.record("key_replaced", key, by: guardian.user, turned_off: key.spare_slot)
    end

    def tell_team(key:, guardian:)
      TeamNotice.tell("replaced_by", key, by: guardian.user)
    end
  end
end
