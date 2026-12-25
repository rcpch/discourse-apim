# frozen_string_literal: true

module DiscourseApim
  # Shows somebody the key itself. The controller checks first that it's really them.
  class Key::Reveal
    include Service::Base

    params do
      attribute :key_id, :integer

      validates :key_id, presence: true
    end

    model :key
    policy :can_see_key
    policy :key_is_working

    model :secrets
    step :log

    private

    def fetch_key(params:)
      Key.find_by(id: params.key_id)
    end

    def can_see_key(guardian:, key:)
      guardian.can_reveal_apim_key?(key)
    end

    def key_is_working(key:)
      key.active?
    end

    def fetch_secrets(key:)
      Key::Action::ReadSecrets.call(key:)
    end

    def log(key:, guardian:)
      AuditLog.record("key_shown", key, by: guardian.user)
    end
  end
end
