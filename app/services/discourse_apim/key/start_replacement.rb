# frozen_string_literal: true

module DiscourseApim
  # Hands out the spare key. Both work until the old one is turned off.
  class Key::StartReplacement
    include Service::Base

    params do
      attribute :key_id, :integer

      validates :key_id, presence: true
    end

    model :key
    policy :can_see_key
    policy :can_manage_key
    policy :key_is_working

    model :secrets
    only_if(:not_started) { step :start_replacing }
    step :log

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

    def fetch_secrets(key:)
      Key::Action::ReadSecrets.call(key:)
    end

    def not_started(key:)
      !key.replacing_since
    end

    def start_replacing(key:)
      key.update!(replacing_since: Time.now)
    end

    def log(key:, guardian:)
      AuditLog.record("key_replacement_started", key, by: guardian.user)
    end
  end
end
