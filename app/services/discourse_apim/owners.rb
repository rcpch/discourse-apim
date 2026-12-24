# frozen_string_literal: true

module DiscourseApim
  # Works out which Discourse user or group each key belongs to. An admin's choice
  # wins, including anyone they've invited, then an Azure user we've already confirmed
  # is theirs, then an Azure user with exactly the same email address.
  class Owners
    def initialize(azure_users)
      @azure_users = azure_users
    end

    def update
      Key.where(assigned: true, user_id: nil, group_id: nil).update_all(assigned: false)
      Key
        .where(assigned: true)
        .where.not(user_id: nil)
        .where.not(user_id: User.select(:id))
        .update_all(user_id: nil, assigned: false)
      Key
        .where(assigned: true)
        .where.not(group_id: nil)
        .where.not(group_id: Group.select(:id))
        .update_all(group_id: nil, assigned: false)
      # Most were given theirs when they first logged in
      Key::GiveToInvitee.call(params: {})
      # In case the same people are invited again, but not to have a key
      Key
        .where.not(invited_email: nil)
        .where.not(id: Key.waiting_for_owner)
        .update_all(Key::NOT_INVITED)

      groups = confirmed_groups
      users = confirmed_users
      emails = users_by_email

      Key.owner_not_chosen.find_each do |key|
        group_id = groups[key.azure_user_id]
        user_id =
          users[key.azure_user_id] || emails[key.azure_user_email.to_s.downcase] if !group_id
        next if key.group_id == group_id && key.user_id == user_id

        # An admin might have just chosen someone
        Key.where(id: key.id, assigned: false).update_all(group_id: group_id, user_id: user_id)
      end
    end

    private

    def confirmed_groups
      Group
        .where(id: GroupCustomField.where(name: AzureUserId::FIELD).select(:group_id))
        .filter_map { |group| AzureUserId.find(group)&.then { |id| [id, group.id] } }
        .to_h
    end

    def confirmed_users
      UserCustomField
        .where(name: AzureUserId::FIELD, user_id: User.select(:id))
        .pluck(:user_id, :value)
        .filter_map do |user_id, value|
          fields = JSON.parse(value)
          [fields["username"], user_id] if fields["confirmed"]
        rescue JSON::ParserError
          nil
        end
        .to_h
    end

    # Discourse has checked these addresses belong to the people using them
    def users_by_email
      confirmed = confirmed_users
      emails =
        @azure_users.to_h { |user| [user.dig("properties", "email").to_s.downcase, user["name"]] }

      User
        .real
        .activated
        .not_staged
        .joins(:user_emails)
        .where(user_emails: { primary: true })
        .where("lower(user_emails.email) IN (?)", emails.keys.compact_blank.presence || [""])
        .pluck(:id, "lower(user_emails.email)")
        .to_h do |user_id, email|
          azure_id = emails[email]

          # Someone who has since changed their email address keeps their Azure user,
          # even if a newcomer now has the old address
          next email, nil if confirmed.key?(azure_id) && confirmed[azure_id] != user_id

          # Remember it, so they keep their keys if they change their email address
          AzureUserId.confirm(User.find(user_id), azure_id) if !confirmed.value?(user_id)
          [email, user_id]
        end
    end
  end
end
