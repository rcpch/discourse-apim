# frozen_string_literal: true

# Enough of Azure API Management to sync from, sign up to, and read keys back
class FakeAzure
  attr_reader :users, :subscriptions, :products, :calls, :replaced, :definitions
  attr_accessor :first_logged_call

  def initialize
    @first_logged_call = Time.utc(2025, 12, 1)
    @users = {}
    @subscriptions = {}
    @calls = Hash.new { |hash, sid| hash[sid] = [] }
    @errors = []
    @matching_keys = []
    @replaced = []
    @products = []
    @apis = []
    @definitions = {}
    add_api("growth", path: "growth/v1")
    @apis << { "name" => "growth;rev=2", "properties" => { "displayName" => "Growth API" } }
    add_product("free", approval: false, quota: [250, 2_592_000], description: "For **small** use")
    add_product("paid", approval: true)
  end

  def add_api(name, path:, version: nil, versioning: nil, type: nil)
    @definitions[name] = { "paths" => {} }
    @apis << {
      "name" => name,
      "properties" => {
        "displayName" => "#{name.capitalize} API",
        "path" => path,
        "type" => type,
        "apiVersion" => version,
        "apiVersionSet" => versioning,
        "subscriptionKeyParameterNames" => {
          "header" => "Subscription-Key",
        },
      },
    }
  end

  def add_endpoint(api, method, path, id:, **details)
    paths = @definitions[api]["paths"]
    (paths[path] ||= {})[method] = {
      "operationId" => id,
      "responses" => {
        "200" => {
          "description" => "It worked",
        },
      },
      **details.deep_stringify_keys,
    }
  end

  def add_product(name, approval:, quota: nil, rate: nil, published: true, description: nil)
    limits =
      { "quota" => quota, "rate-limit" => rate }.compact.map do |policy, (calls, seconds)|
        "<#{policy} calls=\"#{calls}\" renewal-period=\"#{seconds}\" />"
      end

    @products << {
      "id" => "/products/#{name}",
      "name" => name,
      "policy" => limits.any? ? "<policies><inbound>#{limits.join}</inbound></policies>" : nil,
      "properties" => {
        "displayName" => name.capitalize,
        "description" => description,
        "approvalRequired" => approval,
        "state" => published ? "published" : "notPublished",
      },
    }
  end

  def add_account(
    id,
    email:,
    product: "free",
    first_name: "x",
    last_name: "y",
    created: "2026-01-01T00:00:00Z",
    scope: nil
  )
    create_or_update_user(user: id, email: email, first_name: first_name, last_name: last_name)
    create_subscription_to_product(
      user: id,
      product: product,
      email: email,
      created: created,
      scope: scope,
    )
  end

  def record(sid, time, operation: "", api: "growth", ms: 80, **counts)
    counts = { success: 0, blocked: 0, failed: 0, other: 0, **counts }
    @calls[sid] << { time:, api:, operation:, ms:, counts: }
  end

  # Calls that went wrong, which count as usage too
  def record_error(sid, time, code, operation: "", reason: "", api: "growth", calls: 1)
    kind =
      if code.zero?
        :success
      elsif [401, 403, 429].include?(code)
        :blocked
      else
        code >= 500 ? :failed : :other
      end

    record(sid, time, operation:, api:, kind => calls)
    @errors << { key: sid, time:, code:, operation:, reason:, api:, calls: }
  end

  def list_apis = @apis
  def api_definition(api:) =
    @definitions[api] || raise(DiscourseApim::AzureApim::Error.new("Can't export #{api}"))
  def list_products = @products
  def list_apis_for_product(product:) = list_apis.first(1)
  def product_policy(product:) = @products.find { |p| p["name"] == product }["policy"]
  def list_users = @users.values
  def list_subscriptions = @subscriptions.values
  def find_user(user:) = @users[user]

  def find_user_by_email(email:)
    @users.values.find { |u| u["properties"]["email"].casecmp?(email) }
  end

  def list_subscriptions_for_user(user:)
    raise DiscourseApim::AzureApim::Error.new("User not found", "ResourceNotFound") if !@users[user]
    @subscriptions.values.select { |s| s["properties"]["ownerId"].end_with?("/users/#{user}") }
  end

  def create_or_update_user(user:, email:, first_name:, last_name:)
    @users[user] = {
      "name" => user,
      "properties" => {
        "email" => email,
        "firstName" => first_name,
        "lastName" => last_name,
      },
    }
  end

  def find_subscription(sid:) = @subscriptions[sid]

  # Like Azure, this changes one that's already there
  def create_subscription_to_product(
    user:,
    product:,
    email:,
    sid: "#{product}-#{user}",
    created: Time.now.utc.iso8601,
    scope: nil
  )
    @subscriptions[sid] = {
      "name" => sid,
      "properties" => {
        "displayName" => "#{product} #{email}",
        "scope" => scope || "/products/#{product}",
        "ownerId" => "/users/#{user}",
        "state" => "active",
        "createdDate" => created,
        "startDate" => Time.zone.parse(created).utc.beginning_of_day.iso8601,
      },
    }
  end

  def move_subscription(sid:, product:)
    @subscriptions[sid]["properties"]["scope"] = "/products/#{product}"
  end

  def change_subscription_state(sid:, state:)
    @subscriptions[sid]["properties"]["state"] = state
  end

  # Every service has a built-in one called "master"
  def show_api_keys(sid:)
    if sid != "master" && !@subscriptions.key?(sid)
      raise DiscourseApim::AzureApim::Error.new("Subscription not found", "ResourceNotFound")
    end

    { "primaryKey" => secret(sid, "primary"), "secondaryKey" => secret(sid, "secondary") }
  end

  # Like Azure's own, these are 32 letters and numbers
  def secret(sid, slot = "primary", version = @replaced.count([sid, slot]))
    Digest::MD5.hexdigest("#{sid} #{slot} #{version}")
  end

  def replace_key(sid:, slot:) = @replaced << [sid, slot]

  # Two keys whose calls come from the same places
  def match(key, other, share: 1.0)
    @matching_keys << { "key" => key, "other" => other, "share" => share }
  end

  def matching_keys(from:) = @matching_keys

  def call_errors(from:, to:)
    @errors
      .select { |error| error[:time] >= from && error[:time] < to }
      .group_by do |error|
        [error[:time].beginning_of_day, *error.values_at(:key, :api, :operation, :code, :reason)]
      end
      .map do |(starts_at, key, api, operation, code, reason), group|
        {
          "key" => key,
          "starts_at" => starts_at.utc.iso8601,
          "api" => api,
          "operation" => operation,
          "code" => code,
          "reason" => reason,
          "calls" => group.sum { |error| error[:calls] },
          "last_at" => group.map { |error| error[:time] }.max.utc.iso8601(7),
        }
      end
  end

  def usage(from:, to:, hourly:) = add_up(from, to, hourly)

  # Azure's reports have the same calls, but not when the last one was
  def reported_usage(from:, to:)
    start = from.utc.iso8601
    add_up(from, to, false).map { |row| row.merge("starts_at" => start, "last_call" => start) }
  end

  def reported_history(key:, from:, to:, hourly:)
    add_up(from, to, hourly)
      .select { |row| row["key"] == key }
      .map { |row| row.merge("last_call" => row["starts_at"]) }
  end

  def api_usage(from:, to:)
    by_api_and_day(from, to).map do |(api, starts_at), calls|
      failed = calls.select { |call| call[:counts][:failed] > 0 }

      {
        **api_calls(api, starts_at, calls),
        "failed" => failed.sum { |call| call[:counts][:failed] },
        "slow" => count_calls(calls.select { |call| call[:ms] >= 1000 }),
        "keys_used" => calls.pluck(:sid).uniq.size,
        "keys_failed" => failed.pluck(:sid).uniq.size,
      }
    end
  end

  def reported_api_usage(from:, to:)
    by_api_and_day(from, to).map { |(api, day), calls| api_calls(api, day, calls) }
  end

  def reported_api_history(api:, from:, to:)
    reported_api_usage(from:, to:).select { |row| row["api"] == api }
  end

  def by_api_and_day(from, to)
    @calls
      .flat_map { |sid, calls| calls.map { |call| call.merge(sid:) } }
      .select { |call| call[:time] >= from && call[:time] < to }
      .group_by { |call| [call[:api], call[:time].beginning_of_day] }
  end

  def api_calls(api, day, calls)
    total = count_calls(calls)

    {
      "api" => api,
      "starts_at" => day.utc.iso8601,
      "calls" => total,
      "average_ms" => calls.sum { |call| call[:ms] * count_calls([call]) }.fdiv(total),
    }
  end

  def count_calls(calls) = calls.sum { |call| call[:counts].values.sum }

  def add_up(from, to, hourly)
    @calls.flat_map do |sid, calls|
      calls
        .select { |call| call[:time] >= from && call[:time] < to }
        .group_by { |call| hourly ? call[:time].beginning_of_hour : call[:time].beginning_of_day }
        .map do |starts_at, batch|
          sums = batch.pluck(:counts).reduce { |a, b| a.merge(b) { |_, x, y| x + y } }
          sums.stringify_keys.merge(
            "key" => sid,
            "starts_at" => starts_at.utc.iso8601,
            "average_ms" => 80.0,
            "last_call" => batch.pluck(:time).max.utc.iso8601(7),
          )
        end
    end
  end

  def endpoint_calls(from:, to:)
    @calls.flat_map do |sid, calls|
      calls
        .select { |call| call[:time] >= from && call[:time] < to }
        .group_by { |call| [call[:time].beginning_of_day, call[:api], call[:operation]] }
        .map do |(starts_at, api, operation), batch|
          {
            "key" => sid,
            "starts_at" => starts_at.utc.iso8601,
            "api" => api,
            "operation" => operation,
            "calls" => batch.sum { |call| call[:counts].values.sum },
          }
        end
    end
  end
end

module ApimHelpers
  def set_up_apim
    SiteSetting.discourse_apim_enabled = true
    SiteSetting.discourse_apim_azure_service_name = "example"
    SiteSetting.discourse_apim_azure_subscription_id = "1"
    SiteSetting.discourse_apim_azure_resource_group_name = "group"
    DiscourseApim::AzureApim.stubs(:instance).returns(azure)
  end

  def sync
    DiscourseApim::Sync.new.keys_and_usage
  end

  # So the plugin has to use Azure's reports
  def hide_logs(message = "No logs")
    %i[first_logged_call usage].each do |read|
      azure.stubs(read).raises(DiscourseApim::AzureApim::LogsError.new(message))
    end
  end

  def show_logs
    azure.unstub(:first_logged_call, :usage)
  end

  def key(azure_id)
    DiscourseApim::Key.find_by!(azure_id: azure_id)
  end

  # Straight into our tables, for tests that don't need Azure
  def add_usage(key, time, hourly:, **counts)
    DiscourseApim::Usage.create!(key: key, hourly: hourly, starts_at: time, **counts)
  end

  # Successful calls on each of these days, counting back from today
  def add_calls(sid, days_ago, calls)
    Array(days_ago).each do |days|
      add_usage(key(sid), days.days.ago.utc.beginning_of_day, hourly: false, success: calls)
    end
  end

  # How an API did on each of these days, counting back from today
  def add_api_usage(days_ago, api: "growth", calls: 100, average_ms: 40, **details)
    Array(days_ago).each do |days|
      DiscourseApim::ApiUsage.create!(
        api_azure_id: api,
        date: days.days.ago.utc.to_date,
        calls:,
        average_ms:,
        failed: 0,
        slow: 0,
        keys_used: 4,
        keys_failed: 0,
        **details,
      )
    end
  end

  # Calls that went wrong
  def add_errors(sid, days_ago, calls, api: "growth", code: 500, reason: "")
    Array(days_ago).each do |days|
      day = days.days.ago.utc.beginning_of_day
      DiscourseApim::CallError.create!(
        key: key(sid),
        starts_at: day,
        last_at: day,
        api_azure_id: api,
        code:,
        reason:,
        calls:,
      )
    end
  end

  # Calls that were turned away because its limit had been reached
  def add_blocked(sid, days_ago, calls)
    add_errors(sid, days_ago, calls, code: 403, reason: "QuotaExceeded")
  end

  # Somebody asking for their key to be moved, which waits for an answer
  def ask_for_plan(key, by:, plan: "paid", reason: "We're opening two more clinics")
    DiscourseApim::Plan.where(azure_id: plan).update_all(requestable: true)
    DiscourseApim::Key::RequestPlan.call(
      guardian: by.guardian,
      params: {
        key_id: key.id,
        plan_id: plan,
        reason: reason,
      },
    )
    key.reload.plan_request
  end

  # Your team asking whether a key's still needed, which waits for an answer
  def ask_if_needed(key, by:, email: nil, due_on: 4.weeks.from_now, token: SecureRandom.hex)
    key.idle_checks.create!(user: by, email:, due_on:, token:)
  end

  # In a browser, on someone's own page
  def get_free_key
    find(".apim-plan[data-plan='free'] .btn").click
    find("#apim-about-new input").fill_in(with: "Northshire Hospital")
    find("#apim-about-new textarea").fill_in(with: "Charts in our patient record")
    find(".apim-plan[data-plan='free'] .btn-primary").click
  end
end

RSpec.configure { |config| config.include ApimHelpers }
