# frozen_string_literal: true

module DiscourseApim
  # Hands out the spare key. Both work until the old one is turned off. If somebody else could have
  # seen the spare, your team can have it replaced first. That stops it working, so whoever's
  # asking has to check that it isn't the one they use, as Azure doesn't know.
  class Key::StartReplacement
    include Service::Base

    params do
      attribute :key_id, :integer
      attribute :checked, :boolean, default: false

      validates :key_id, presence: true
    end

    # So that nobody's given a spare that somebody else is about to replace
    lock(:key_id) do
      model :key
      policy :can_see_key
      policy :can_manage_key
      policy :key_is_working

      only_if(:needs_new_spare) do
        policy :has_checked
        try(AzureApim::Error) { step :replace_spare }
        step :remember_spare_is_new
      end

      model :secrets
      only_if(:not_started) { step :start_replacing }
    end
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

    def needs_new_spare(key:)
      !key.replacing_since && key.notices.open.replacement_due.exists?(new_spare: true)
    end

    def has_checked(params:)
      params.checked
    end

    def replace_spare(key:)
      AzureApim.instance.replace_key(sid: key.azure_id, slot: key.spare_slot)
    end

    # They could stop and start again, and might have put it in their systems by then
    def remember_spare_is_new(key:)
      key.notices.open.replacement_due.update_all(new_spare: false)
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
