# frozen_string_literal: true

module DiscourseApim
  # What someone's email address says about where they work
  class EmailDomains
    # nil if people from different places could have the same one, such as Gmail's
    def organisation(email)
      domain = email.to_s.downcase.split("@").last
      domain if domain && shared.exclude?(domain)
    end

    # Whether it's one of your team or a colleague of theirs, who often make keys for customers
    def team?(email)
      return false if email.blank?
      team.value?(email.downcase) || team_domains.include?(organisation(email))
    end

    def team_member?(user)
      user.present? && team.key?(user.id)
    end

    def team_group?(group)
      team_group_ids.include?(group.id)
    end

    # Whether nobody else can see the keys that belong to this person or group
    def only_team?(owner)
      return team_member?(owner) if owner.is_a?(User)
      team_group?(owner) || groups_with_others.exclude?(owner.id)
    end

    # Whether someone could be invited to have it. If a group has it, they can be invited to
    # join that instead.
    def needs_owner?(key)
      !key.owner || (!key.group && team_member?(key.user))
    end

    # Who to write to about a key. Unless your team has chosen someone, it's nil if that would
    # only reach a colleague.
    def contact_for(key)
      key.contact || [key.azure_contact, key.invited_email].compact.find { |email| !team?(email) }
    end

    # Your team often names keys after the customers they make them for. nil if the customer made
    # it, as they could have called it anything.
    def name_from_team(key)
      key.name_in_azure if !key.azure_contact || team?(key.azure_contact)
    end

    private

    def shared
      @shared ||= SiteSetting.discourse_apim_shared_email_domains.downcase.split("|").to_set
    end

    # Everyone who can see the dashboard, as { user id => email }
    def team
      @team ||=
        begin
          groups = [Group::AUTO_GROUPS[:admins], *SiteSetting.discourse_apim_dashboard_groups_map]
          members = GroupUser.where(group_id: groups).select(:user_id)
          User
            .real
            .where(id: members)
            .joins(:primary_email)
            .pluck(:id, "lower(user_emails.email)")
            .to_h
        end
    end

    def team_group_ids
      @team_group_ids ||= [
        SiteSetting.discourse_apim_team_group.to_i,
        *SiteSetting.discourse_apim_dashboard_groups_map,
      ]
    end

    # Out of the ones that have keys. Your team often makes a customer's group before
    # anybody from there has joined.
    def groups_with_others
      @groups_with_others ||=
        GroupUser
          .where(group_id: Key.where.not(group_id: nil).select(:group_id))
          .where.not(user_id: team.keys)
          .distinct
          .pluck(:group_id)
          .to_set
    end

    # Your admins might not have an address where they work, but your site's own should be
    def team_domains
      @team_domains ||=
        [SiteSetting.contact_email, *team.values].filter_map { |email| organisation(email) }.to_set
    end
  end
end
