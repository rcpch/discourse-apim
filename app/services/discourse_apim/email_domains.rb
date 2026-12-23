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

    def team_domains
      @team_domains ||= team.values.filter_map { |email| organisation(email) }.to_set
    end
  end
end
