# frozen_string_literal: true

module DiscourseApim
  # For when your team has asked somebody to replace a key, and it doesn't need replacing after
  # all. Its owner is told, as they could be about to.
  class Key::StopAskingForReplacement
    include Service::Base

    params do
      attribute :key_id, :integer
      validates :key_id, presence: true
    end

    policy :can_manage_keys
    model :key
    model :replacement_request
    step :withdraw
    step :log
    step :tell_owner

    private

    def can_manage_keys(guardian:)
      guardian.can_manage_apim?
    end

    def fetch_key(params:)
      Key.find_by(id: params.key_id)
    end

    def fetch_replacement_request(key:)
      key.notices.open.replacement_due.last
    end

    def withdraw(replacement_request:)
      replacement_request.update!(resolved_at: Time.now)
    end

    def log(key:, guardian:)
      AuditLog.record("key_replacement_request_withdrawn", key, by: guardian.user)
    end

    def tell_owner(key:)
      OwnerMessage.enqueue("replacement_withdrawn", key)
    end
  end
end
