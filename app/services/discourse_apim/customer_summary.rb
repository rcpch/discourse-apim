# frozen_string_literal: true

module DiscourseApim
  # Somebody's API keys, for your team to see beside what they've written
  class CustomerSummary
    SHOWN = 3

    class << self
      # Whoever started it. In a message, that could be your team writing to a customer.
      def for_topic(guardian, topic)
        return new(guardian, [topic.user]) if !topic.private_message?
        new(guardian, [topic.user, *topic.allowed_users], topic.allowed_groups)
      end

      def for_user(guardian, user)
        new(guardian, [user])
      end
    end

    def initialize(guardian, users, groups = [])
      @guardian = guardian
      # Your team can be in lots of customers' groups
      @users = users.compact.uniq.reject { |user| domains.team_member?(user) }
      @groups = groups.reject { |group| team_group_ids.include?(group.id) }
    end

    # nil if they don't have any
    def as_json(*)
      keys = own_keys.presence || likely_keys
      return if keys.empty?

      rows =
        Dashboard
          .new(@guardian)
          .rows_for(keys)
          .sort_by { |row| [row[:needs_attention] ? 0 : 1, -row[:calls]] }

      {
        keys: rows.first(SHOWN),
        others: [rows.size - SHOWN, 0].max,
        likely: own_keys.empty?,
        can_manage: @guardian.can_manage_apim?,
        usage_known: Sync.last_synced_at.present?,
      }
    end

    private

    def own_keys
      @own_keys ||=
        begin
          theirs = GroupUser.where(user_id: @users).select(:group_id)
          Key
            .where(user_id: @users)
            .or(Key.where(group_id: theirs))
            .or(Key.where(group_id: @groups))
            .to_a
        end
    end

    # Ones that nobody's been given yet, where whoever has it in Azure works at the same place
    def likely_keys
      places =
        @users
          .reject { |user| domains.team?(user.email) }
          .filter_map { |user| domains.organisation(user.email) }
      return [] if places.empty?

      Key
        .where(user_id: nil, group_id: nil, state: "active")
        .where("split_part(lower(COALESCE(contact, azure_user_email)), '@', 2) IN (?)", places)
        .to_a
    end

    def team_group_ids
      @team_group_ids ||= [
        SiteSetting.discourse_apim_team_group.to_i,
        *SiteSetting.discourse_apim_dashboard_groups_map,
      ]
    end

    def domains
      @domains ||= EmailDomains.new
    end
  end
end
