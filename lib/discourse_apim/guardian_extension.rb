# frozen_string_literal: true

module DiscourseApim
  module GuardianExtension
    # Every customer's plan, usage and contact details, but never their keys
    def can_see_apim_dashboard?
      return false if !authenticated? || !DiscourseApim.configured?
      is_admin? || @user.in_any_groups?(SiteSetting.discourse_apim_dashboard_groups_map)
    end

    # Who each key belongs to, what they've agreed to, guides and plans. Anyone who can choose
    # who a key belongs to could give it to themselves.
    def can_manage_apim?
      return false if !can_see_apim_dashboard?
      is_admin? || @user.in_any_groups?(SiteSetting.discourse_apim_manager_groups_map)
    end

    # Someone who hasn't joined yet, to have a key that their organisation is already using
    def can_invite_apim_owner?
      can_manage_apim? && can_invite_to_forum? && SiteSetting.allow_email_invites
    end

    # Discourse only lets admins invite lots of people at once, and sites can turn that off
    def can_bulk_invite_apim_owners?
      can_invite_apim_owner? && can_bulk_invite_to_forum? && SiteSetting.allow_bulk_invite
    end

    # Lots of customers at once. Discourse limits how many messages everyone else can send in a
    # day, and most would be over that.
    def can_message_apim_customers?
      can_manage_apim? && is_staff?
    end

    # The APIs on offer. People can always read about the ones they have a key for.
    def can_see_apim_reference?
      return false if !DiscourseApim.configured?
      is_admin? || @user.in_any_groups?(SiteSetting.discourse_apim_reference_groups_map)
    end

    # The page listing a person's or group's keys
    def can_see_apim_owner?(owner)
      return false if !authenticated? || !owner || (owner.is_a?(::Group) && owner.automatic)
      is_admin? || uses_apim_keys_of?(owner)
    end

    # The key itself. Admins can see a group's, because they set those up, but a
    # person's is only for them.
    def can_reveal_apim_key?(key)
      return false if !authenticated? || !key.owner
      uses_apim_keys_of?(key.owner) || (key.group.present? && is_admin?)
    end

    # Replacing a key can take a live system down, so if a group has owners it's up to them
    def can_manage_apim_owner?(owner)
      return false if !can_see_apim_owner?(owner)
      return uses_apim_keys_of?(owner) if owner.is_a?(::User)

      is_admin? || !owner.group_users.exists?(owner: true) ||
        owner.group_users.exists?(owner: true, user_id: @user.id)
    end

    # Whether they still need a key that nobody's using. Your team can say so for them, such as
    # if they've replied by email.
    def can_answer_for_apim_key?(key)
      can_manage_apim? || can_manage_apim_owner?(key.owner)
    end

    private

    def uses_apim_keys_of?(owner)
      if owner.is_a?(::Group)
        owner.group_users.exists?(user_id: @user.id)
      else
        owner.id == @user.id
      end
    end
  end
end
