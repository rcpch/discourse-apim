require 'net/http'
require_relative '../../services/azure_apim'
require_relative '../../services/azure_user_id'
require_relative '../../services/subscription_year'

class ApimController < ::ApplicationController
  before_action :ensure_logged_in

  def find_group(param_name, ensure_member: true)
    name = params.require(param_name)
    group = Group.find_by("LOWER(name) = ?", name.downcase)

    # Being able to see a group is not enough to access its API keys -
    # you must be a member of the group, or an admin
    raise Discourse::NotFound if ensure_member && !can_access_group_keys?(group)

    group
  end

  def can_access_group_keys?(group)
    group &&
      current_user &&
      (
        guardian.is_admin? ||
        GroupUser.exists?(group_id: group.id, user_id: current_user.id)
      )
  end

  def subscriptions_for_azure_user(username)
    return [] unless username

    begin
      AzureAPIM.instance.list_subscriptions_for_user(user: username)
    rescue AzureAPIMError => e
      # If you've never signed up you won't have a user in Azure
      if e.code != "ResourceNotFound"
        raise e
      end

      []
    end
  end

  def subscription_for_product(product, subscriptions)
    subscriptions.find { |subscription|
      subscription["properties"]["scope"] == product["id"]
    }
  end

  def subscription_for_product_name(product_name, subscriptions)
    subscriptions.find { |subscription|
      subscription["properties"]["scope"].end_with?("/#{product_name}")
    }
  end

  def build_product_data(product, subscription)
    {
      "product" => product["name"],
      "displayName" => product["properties"]["displayName"] || product["name"],
      "enabled" => subscription != nil
    }
  end

  def is_weird_azure_default_product(product)
    ["starter", "unlimited"].include?(product["name"])
  end

  # Everything else needs an admin to sign you up
  def self_service?(product)
    product["properties"]["approvalRequired"] == false && !is_weird_azure_default_product(product)
  end

  def list(azure_username, &include_product)
    # Everything you could have credentials for
    products = AzureAPIM.instance.list_products
      .select { |product| !is_weird_azure_default_product(product) }

    # What you actually have credentials for
    subscriptions = subscriptions_for_azure_user(azure_username)

    subscriptions_by_product = products.map { |product|
      [product, subscription_for_product(product, subscriptions)]
    }

    subscriptions_by_product.filter_map { |product, subscription|
      build_product_data(product, subscription) if include_product.call(product, subscription)
    }
  end

  def list_for_user
    product_data = list(AzureUserId.find(current_user)) { |product| self_service?(product) }

    ret = {
      "api_keys": product_data
    }

    render json: ret
  end

  def list_for_group
    # checks we are a member or can admin this group
    group = find_group(:id)
    username = AzureUserId.find(group)

    product_data = list(username) { |product, subscription|
      guardian.is_admin? || subscription != nil
    }

    ret = {
      "api_keys": product_data
    }

    # Only admins need this - it gates the username editor on the group's
    # API keys page
    ret[:username] = username.to_s if guardian.is_admin?

    render json: ret
  end

  def create_for_user
    user = current_user
    apim = AzureAPIM.instance

    product = apim.list_products.find { |p| p["name"] == params[:product] }
    return head 404 unless product && self_service?(product)

    username = AzureUserId.find_or_create(user)
    existing = subscription_for_product(product, subscriptions_for_azure_user(username))

    # Signing up again would reactivate a key that an admin has suspended
    return head(existing["properties"]["state"] == "active" ? 201 : 403) if existing

    # Required by Azure but we don't need them
    # Fill them in with data that doesn't look bad in their UI
    first_name, last_name = user.email.split("@")

    apim.create_or_update_user(
      user: username,
      email: user.email,
      first_name: first_name,
      last_name: last_name || first_name
    )

    apim.create_subscription_to_product(
      user: username,
      email: user.email,
      product: product["name"]
    )

    head 201
  end

  def create_for_group
    # only admins can create on behalf of paying customers
    return head 403 unless guardian.is_admin?

    group = find_group(:id)
    username = AzureUserId.find_or_create(group)

    # Required by Azure but we don't need them
    # Fill them in with data that doesn't look bad in their UI
    first_name = group.name
    last_name = AzureUserId::GROUP_LAST_NAME
    email = "#{username}@discourse-group-placeholders.rcpch.ac.uk"

    apim = AzureAPIM.instance

    apim.create_or_update_user(
      user: username,
      email: email,
      first_name: first_name,
      last_name: last_name
    )

    apim.create_subscription_to_product(
      user: username,
      email: email,
      product: params[:product]
    )

    head 201
  end

  # Admins can point a group at an existing APIM user (eg. one created by
  # hand in the Azure portal) to adopt its subscriptions - see the README
  def update_username_for_group
    return head 403 unless guardian.is_admin?

    group = find_group(:id)
    username = params.require(:username).strip

    # The username gets interpolated into Azure request paths, so keep it to
    # characters that are safe there
    return head 422 unless username.match?(/\A[\w.\-@]+\z/)

    AzureUserId.confirm(group, username)

    render json: { "username": username }
  end

  def show_for_user
    subscriptions = subscriptions_for_azure_user(AzureUserId.find(current_user))
    subscription = subscription_for_product_name(params[:product], subscriptions)

    return head 404 unless subscription

    ret = AzureAPIM.instance.show_api_keys(
      sid: subscription['name']
    )

    render json: ret
  end

  def show_for_group
    group = find_group(:id)
    subscriptions = subscriptions_for_azure_user(AzureUserId.find(group))

    subscription = subscription_for_product_name(params[:product], subscriptions)

    return head 404 unless subscription

    ret = AzureAPIM.instance.show_api_keys(
      sid: subscription['name']
    )

    render json: ret
  end

  # Fetched on demand rather than with the list, as the Azure usage report can be slow
  def usage_this_year_for_user
    subscriptions = subscriptions_for_azure_user(AzureUserId.find(current_user))
    render_usage_this_year(subscription_for_product_name(params[:product], subscriptions))
  end

  def usage_this_year_for_group
    group = find_group(:id)
    subscriptions = subscriptions_for_azure_user(AzureUserId.find(group))
    render_usage_this_year(subscription_for_product_name(params[:product], subscriptions))
  end

  private

  def render_usage_this_year(subscription)
    return head 404 unless subscription

    usage = usage_this_subscription_year(subscription)
    return head 502 unless usage

    render json: usage
  end

  # Successful calls since the most recent anniversary of the subscription being created
  def usage_this_subscription_year(subscription)
    created_date = subscription.dig("properties", "createdDate")
    return nil unless created_date

    start_time, period_end = SubscriptionYear.current_period(created_at: Time.parse(created_date))
    subscription_name = subscription["name"]

    # The report covers every subscription, not just this one, so it can be
    # shared by anyone whose usage year started at the same time - and APIM's
    # analytics lag behind reality anyway
    rows = Discourse.cache.fetch(
      "discourse-apim:usage-by-subscription:#{start_time.utc.iso8601}",
      expires_in: 15.minutes
    ) do
      AzureAPIM.instance.usage_by_subscription_since(start_time: start_time)
    end
    row = rows.find { |r| r["subscriptionId"].to_s.split("/")[-1] == subscription_name }

    {
      "count" => row ? row["callCountSuccess"] : 0,
      "periodStart" => start_time.iso8601,
      "periodEnd" => period_end.iso8601
    }
  rescue AzureAPIMError, ArgumentError, TypeError, Net::OpenTimeout, Net::ReadTimeout => e
    Rails.logger.warn("discourse-apim: failed to fetch subscription year usage for #{subscription["name"]}: #{e.message}")
    nil
  end
end
