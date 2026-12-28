# frozen_string_literal: true

module DiscourseApim
  # Tells the team when something happens to a key, and who did it if we know. Also when an API
  # starts having problems.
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
        path: kind == "deleted" || !key.id ? "/apim" : "/apim?key=#{key.id}",
        **details,
      )
    end

    # Ones that nobody was using, which are turned off together
    def self.retired(key_ids, by:)
      send_to_team(
        by,
        kind: "team.retired",
        count: key_ids.size,
        username: by.username,
        path: "/apim?show=suspended",
      )
    end

    # Ones that nobody had used for a year, which are replaced together
    def self.replaced(key_ids, by:)
      send_to_team(
        by,
        kind: "team.replaced_unused",
        count: key_ids.size,
        username: by.username,
        path: "/apim?show=replaced",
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
        changes << ["moved", key, { from: old.name }] if !key.same_plan?(old)
      end

      if changes.size > MOST_AT_ONCE
        send_to_team(nil, kind: "team.several", number: changes.size, path: "/apim")
      else
        changes.each { |kind, key, details| tell(kind, key, **details.to_h) }
      end
    end

    # Each problem once, however long it goes on for. Calls can start and stop failing several
    # times in a day, so it's only a new one if it wasn't there yesterday.
    def self.api_problems
      # So that they're told about any there are when there's somebody to tell
      return if !team

      told = PluginStore.get(Sync::STORE, "api_problems_told") || {}
      told = told.select { |_, date| date >= Date.current.yesterday.iso8601 }
      now =
        ApiHealth
          .for(Api.all)
          .values
          .flat_map(&:current_problems)
          .index_by { |problem| "#{problem.kind}:#{problem.api.azure_id}" }
      PluginStore.set(
        Sync::STORE,
        "api_problems_told",
        told.merge(now.transform_values { Date.current.iso8601 }),
      )

      path = "/apim/api-health"
      problems = now.except(*told.keys).values.uniq(&:api)
      if problems.size > MOST_AT_ONCE
        send_to_team(nil, kind: "team.api_several", number: problems.size, path: path)
      else
        problems.each do |problem|
          send_to_team(nil, kind: "team.api_#{problem.kind}", api: problem.api.name, path: path)
        end
      end
    end

    def self.team
      DiscourseApim.team if SiteSetting.discourse_apim_team_notices
    end
    private_class_method :team

    # Everyone who can see the dashboard, apart from whoever did it
    def self.send_to_team(by, data)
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
