# frozen_string_literal: true

module DiscourseApim
  # Gives people the keys your team invited them to have, once they've joined
  class Key::GiveToInvitee
    include Service::Base

    params do
      # Everyone who's joined, if this is left out
      attribute :user_id, :integer
    end

    model :keys, optional: true

    each :keys do
      model :invitee
      step :give_key
      step :log
      step :notify_invitee
    end

    private

    # Discourse has checked that people's addresses belong to them
    def fetch_keys(params:)
      joined = User.real.activated.not_staged.where({ id: params.user_id }.compact)
      addresses = UserEmail.where(user: joined).select("lower(email)")
      Key.waiting_for_owner.where(invited_email: addresses)
    end

    def fetch_invitee(key:)
      User.find_by_email(key.invited_email)
    end

    def give_key(key:, invitee:)
      key.update!(user: invitee, group: nil, assigned: true, **Key::NOT_INVITED)
    end

    def log(key:)
      AuditLog.record("key_assigned", key, by: Discourse.system_user)
    end

    # They've only just arrived, so they need to know where it is
    def notify_invitee(key:, invitee:)
      Notification.create!(
        notification_type: Notification.types[:discourse_apim_alert],
        user: invitee,
        data: {
          kind: "given",
          key_name: key.name,
          path: DiscourseApim.owner_path(invitee),
        }.to_json,
      )
    end
  end
end
