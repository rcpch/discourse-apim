# frozen_string_literal: true

module DiscourseApim
  # For when your team has invited the wrong person to have a key
  class Key::CancelInvite
    include Service::Base

    params do
      attribute :key_id, :integer
      validates :key_id, presence: true
    end

    policy :can_manage_keys
    model :key

    transaction do
      step :withdraw_invite
      step :stop_waiting
    end

    step :log

    private

    def can_manage_keys(guardian:)
      guardian.can_manage_apim?
    end

    def fetch_key(params:)
      Key.waiting_for_owner.find_by(id: params.key_id)
    end

    def withdraw_invite(key:, guardian:)
      Key::Action::WithdrawInvite.call(key:, guardian:)
    end

    def stop_waiting(key:)
      key.update!(Key::NOT_INVITED)
    end

    def log(key:, guardian:)
      AuditLog.record("owner_invite_cancelled", key, by: guardian.user)
    end
  end
end
