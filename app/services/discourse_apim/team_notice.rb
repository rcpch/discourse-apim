# frozen_string_literal: true

module DiscourseApim
  # Tells the team when something happens to a key, and who did it if we know
  class TeamNotice
    # Any more than this at once are sent as one
    MOST_AT_ONCE = 5

    def self.tell(kind, key, by: nil, **details)
      send_to_team(
        by,
        kind: "team.#{kind}",
        key_name: key.name,
        customer: key.customer,
        username: by&.username,
        path: kind == "deleted" ? "/apim" : "/apim?key=#{key.id}",
        **details,
      )
    end

    # What's different since the last update, as { Azure's ID => key }. Azure doesn't tell us
    # who made these changes.
    def self.changed_in_azure(before, after)
      changes = before.except(*after.keys).values.map { |key| ["deleted", key] }

      after.each do |id, key|
        old = before[id]
        next changes << ["created", key] if !old

        changes << [key.state, key] if key.state != old.state
        moved = old.slice(:plan_azure_id, :api_azure_id) != key.slice(:plan_azure_id, :api_azure_id)
        changes << ["moved", key, { from: old.name }] if moved
      end

      if changes.size > MOST_AT_ONCE
        send_to_team(nil, kind: "team.several", number: changes.size, path: "/apim")
      else
        changes.each { |kind, key, details| tell(kind, key, **details.to_h) }
      end
    end

    # Everyone who can see the dashboard, apart from whoever did it
    def self.send_to_team(by, data)
      team = DiscourseApim.team if SiteSetting.discourse_apim_team_notices
      return if !team

      team
        .users
        .activated
        .not_suspended
        .where.not(id: by&.id)
        .select { |user| user.guardian.can_see_apim_dashboard? }
        .each do |user|
          Notification.create!(
            notification_type: Notification.types[:discourse_apim_alert],
            user: user,
            data: data.compact.to_json,
          )
        end
    end
    private_class_method :send_to_team
  end
end
