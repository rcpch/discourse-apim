# frozen_string_literal: true

module DiscourseApim
  # Stops the link in someone's invitation from working, unless it's for another key as well
  class Key::Action::WithdrawInvite < Service::ActionBase
    option :key
    option :guardian

    def call
      return if !key.invited_email || others_waiting?
      Invite
        .where(email: key.invited_email, invited_by: key.invited_by, redemption_count: 0)
        .find_each { |invite| invite.trash!(guardian.user) }
    end

    private

    def others_waiting?
      Key
        .waiting_for_owner
        .where.not(id: key.id)
        .exists?(invited_email: key.invited_email, invited_by: key.invited_by)
    end
  end
end
