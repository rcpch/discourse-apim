# frozen_string_literal: true

module DiscourseApim
  # Creates a key on a plan. The caller decides who is allowed to.
  class SignUp
    GROUP_EMAIL_HOST = "discourse-group-placeholders"

    class Suspended < StandardError
    end

    # details are what they've said about who they are and what it's for
    def initialize(owner, plan, details = {})
      @owner = owner
      @plan = plan
      @details = details
      @azure = AzureAPIM.instance
    end

    def run
      # They might already have one through a different Azure user
      key = Key.owned_by(@owner).find_by(plan_azure_id: @plan.azure_id)
      raise Suspended if key && !key.active?

      key ||= create_key
      key.update!(@details.compact)
      key
    end

    private

    def create_key
      azure_user = AzureUserId.find_or_create(@owner)
      subscription = existing(azure_user)

      # Signing up again would reactivate a key that has been suspended
      raise Suspended if subscription && subscription["properties"]["state"] != "active"

      if !subscription
        if !@azure.find_user(user: azure_user)
          @azure.create_or_update_user(user: azure_user, email: email(azure_user), **names)
        end
        @azure.create_subscription_to_product(
          user: azure_user,
          email: email(azure_user),
          product: @plan.azure_id,
        )
        subscription = existing(azure_user)
      end

      key = Sync.new(azure: @azure).store_key(subscription)
      key.update!(:user_id => nil, :group_id => nil, owner_column => @owner.id) if !key.assigned
      key
    end

    def group?
      @owner.is_a?(Group)
    end

    def owner_column
      group? ? :group_id : :user_id
    end

    # Azure needs an address and names. Nothing is ever sent to a group's.
    def email(azure_user)
      return @owner.email if !group?
      "#{azure_user}@#{GROUP_EMAIL_HOST}.#{Discourse.current_hostname}"
    end

    def names
      return { first_name: @owner.name, last_name: AzureUserId::GROUP_LAST_NAME } if group?

      first_name, last_name = @owner.email.split("@")
      { first_name: first_name, last_name: last_name || first_name }
    end

    def existing(azure_user)
      @azure
        .list_subscriptions_for_user(user: azure_user)
        .find { |s| s["properties"]["scope"].to_s.end_with?("/products/#{@plan.azure_id}") }
    rescue AzureAPIMError => e
      raise if e.code != "ResourceNotFound"
    end
  end
end
