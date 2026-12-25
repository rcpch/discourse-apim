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
      @azure = AzureApim.instance
    end

    def run
      # Two at once could each make one
      DistributedMutex.synchronize("discourse-apim-sign-up-#{owner_column}-#{@owner.id}") do
        # They might already have one through a different Azure user
        key = Key.owned_by(@owner).find_by(plan_azure_id: @plan.azure_id)
        raise Suspended if key && !key.active?

        key ||= create_key
        key.update!(@details.compact)
        key
      end
    end

    private

    def create_key
      azure_user = AzureUserId.find_or_create(@owner)
      subscriptions = on_plan(azure_user)
      # They can't get round it by asking for another
      raise Suspended if subscriptions.any? { |s| s["properties"]["state"] != "active" }

      subscription = first_available(subscriptions) || create_subscription(azure_user)
      key = Sync.new(azure: @azure).store_key(subscription)
      key.update!(:user_id => nil, :group_id => nil, owner_column => @owner.id)
      key
    end

    def on_plan(azure_user)
      @azure
        .list_subscriptions_for_user(user: azure_user)
        .select { |s| s["properties"]["scope"].to_s.end_with?("/products/#{@plan.azure_id}") }
    rescue AzureApim::Error => e
      raise if e.code != "ResourceNotFound"
      []
    end

    # Your team might have given one to somebody else, or be keeping it for them
    def first_available(subscriptions)
      chosen = Key.where.not(id: Key.owner_not_chosen).where.not(id: Key.owned_by(@owner))
      taken = chosen.pluck(:azure_id)
      subscriptions.find { |s| taken.exclude?(s["name"]) }
    end

    def create_subscription(azure_user)
      if !@azure.find_user(user: azure_user)
        @azure.create_or_update_user(user: azure_user, email: email(azure_user), **names)
      end

      id = unused_id(azure_user)
      @azure.create_subscription_to_product(
        sid: id,
        user: azure_user,
        email: email(azure_user),
        product: @plan.azure_id,
      )
      @azure.find_subscription(sid: id)
    end

    # A key that was made for this plan keeps its ID when it's moved off it. Azure would put it
    # back on if we used that ID again, and could cut off a live system.
    def unused_id(azure_user)
      id = "#{@plan.azure_id}-#{azure_user}"
      @azure.find_subscription(sid: id) ? "#{id}-#{SecureRandom.hex(4)}" : id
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
  end
end
