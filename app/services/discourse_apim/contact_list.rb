# frozen_string_literal: true

module DiscourseApim
  # How your team can reach whoever has these keys. The email addresses are for the ones they
  # can't message here.
  class ContactList
    alias read_attribute_for_serialization public_send

    def initialize(key_ids, guardian)
      @key_ids = key_ids
      @guardian = guardian
      @domains = EmailDomains.new
    end

    # One for each person or group, however many of the keys are theirs. People who are in one of
    # the groups see its message, so they don't get another for a key of their own.
    def addressees
      @addressees ||=
        messageable
          .group_by { |key| group_by_member[key.user_id] || key.owner }
          .map { |owner, keys| Addressee.new(owner, keys) }
          .sort_by { |addressee| addressee.customer.downcase }
    end

    # Leaves out anyone who'll see a message, as they could also be who to write to about a key
    # that isn't theirs here
    def emails
      others.filter_map { |key| email_for(key) }.uniq.sort - messaged_emails
    end

    # Customers that your team can't reach until somebody says who to write to
    def unreachable
      others.reject { |key| email_for(key) }.map(&:customer).uniq.sort_by(&:downcase)
    end

    private

    def keys
      @keys ||=
        Key
          .where(id: @key_ids)
          .includes(:plan, :api, :user, :group)
          .reject { |key| key.agreed == "ours" }
    end

    def messageable
      @messageable ||=
        begin
          owners = keys.filter_map(&:owner).uniq.select { |owner| can_message?(owner) }
          keys.select { |key| owners.include?(key.owner) }
        end
    end

    def others
      keys - messageable
    end

    # If only your own team can see a key, a message wouldn't reach the customer
    def can_message?(owner)
      @guardian.can_message_apim_customers? && !@domains.only_team?(owner) &&
        @guardian.can_send_private_message?(owner)
    end

    # { user id => one of the groups they're in }
    def group_by_member
      @group_by_member ||=
        begin
          groups = messageable.filter_map(&:group).index_by(&:id)
          GroupUser
            .where(group_id: groups.keys, user_id: messageable.filter_map(&:user_id))
            .pluck(:user_id, :group_id)
            .to_h
            .transform_values { |id| groups[id] }
        end
    end

    def messaged_emails
      groups, people = addressees.map(&:owner).partition { |owner| owner.is_a?(Group) }
      members = GroupUser.where(group_id: groups).pluck(:user_id)
      UserEmail.where(user_id: [*people.map(&:id), *members]).pluck("lower(email)")
    end

    def email_for(key)
      @domains.contact_for(key)&.downcase
    end
  end
end
