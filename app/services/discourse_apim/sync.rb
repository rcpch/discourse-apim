# frozen_string_literal: true

module DiscourseApim
  # Keeps our copy of Azure's plans, keys and usage up to date. Only ever reads from Azure.
  class Sync
    STORE = "discourse-apim"
    BACKFILL_WINDOWS = 500
    # Enough to compare this month with the last one
    FIRST_DAYS = 62
    CATALOGUE_CACHE_TIME = 1.hour
    # Calls take a few minutes to appear in Azure's reports
    OVERLAP = 2.hours
    # A day can take 25 report calls, and Azure only allows about 100 a minute
    CATCH_UP_DAYS = 8
    # Every service has this one, for Azure's own test console. It opens every API, so
    # nobody should be able to give it to a customer.
    BUILT_IN_KEY = "master"

    def self.last_synced_at
      PluginStore.get(STORE, "last_synced_at")&.then { |time| Time.zone.parse(time) }
    end

    def self.last_error
      PluginStore.get(STORE, "last_error")
    end

    # Enough history for reports and alerts to be right
    def self.history_ready?
      PluginStore.get(STORE, "history_ready").present?
    end

    # Enough to know what's happened in the last 24 hours
    def self.day_ready?
      hourly_from.present? && hourly_from <= 24.hours.ago
    end

    def self.ready?
      history_ready? && last_synced_at.present? && last_synced_at > 2.hours.ago
    end

    # nil if Azure couldn't be reached
    def self.run
      DistributedMutex.synchronize("discourse-apim-sync", validity: 5.minutes) do
        sync = new
        sync.keys_and_usage
        PluginStore.remove(STORE, "last_error")
        sync
      end
    rescue AzureAPIMError => e
      note_error(e)
      nil
    ensure
      Dashboard.publish_update
    end

    def self.note_error(error)
      Rails.logger.warn("discourse-apim: could not update from Azure: #{error.message}")
      PluginStore.set(STORE, "last_error", error.message.truncate(300))
    end

    def self.hourly_from
      PluginStore.get(STORE, "hourly_from")&.then { |time| Time.zone.parse(time) }
    end

    def self.daily_from
      PluginStore.get(STORE, "daily_from")&.then { |time| Time.zone.parse(time) }
    end

    def self.policy_limits(xml)
      return {} if xml.blank?

      document = Nokogiri.XML(xml)
      quota = document.at_css("inbound > quota[calls]")
      rate = document.at_css("inbound > rate-limit[calls]")

      {
        quota_calls: quota&.[]("calls")&.to_i,
        quota_seconds: quota&.[]("renewal-period")&.to_i,
        rate_calls: rate&.[]("calls")&.to_i,
        rate_seconds: rate&.[]("renewal-period")&.to_i,
      }
    end

    def initialize(azure: AzureAPIM.instance, now: Time.now.utc)
      @azure = azure
      @now = now.utc
    end

    # Plans and APIs rarely change, and need a few calls each
    def catalogue
      apis = @azure.list_apis.reject { |api| api["name"].include?(";rev=") }
      replace(Api, apis.map { |api| api_attributes(api) })
      replace(Plan, @azure.list_products.map { |product| plan_attributes(product) })
      PluginStore.set(STORE, "catalogue_synced_at", @now.iso8601)
    end

    def keys_and_usage
      catalogue if catalogue_stale?
      keys

      # Goes back to the last update, so an outage doesn't leave a gap
      last = self.class.last_synced_at || @now
      since = last - OVERLAP
      first_hour = [since, @now - Usage::HOURLY_RETENTION].max.beginning_of_hour

      windows(since.beginning_of_day, @now, 1.day)
        .first(CATCH_UP_DAYS)
        .each do |day|
          up_to = [day + 1.day, @now].min
          usage(day, hourly: false)
          windows([first_hour, day].max, up_to, 1.hour).each { |hour| usage(hour, hourly: true) }

          # After each day, so if this stops part way it carries on from here next time
          PluginStore.set(STORE, "last_synced_at", up_to.iso8601) if up_to >= last
        end
    end

    def keys
      users = @azure.list_users.index_by { |user| user["name"].downcase }
      subscriptions = @azure.list_subscriptions
      # More likely a fault than everyone leaving at once, and we'd forget who owns each key
      if subscriptions.empty? && Key.exists?
        raise AzureAPIMError.new("Azure says there are no subscriptions")
      end

      customers = subscriptions.reject { |subscription| subscription["name"] == BUILT_IN_KEY }
      replace(Key, customers.map { |subscription| key_attributes(subscription, users) })
      Usage.where.not(key_id: Key.select(:id)).delete_all
      Alert.where.not(key_id: Key.select(:id)).delete_all
      Owners.new(users.values).update
    end

    def store_key(subscription)
      user = @azure.find_user(user: subscription["properties"]["ownerId"].split("/").last)
      users = user ? { user["name"].downcase => user } : {}
      upsert(Key, [key_attributes(subscription, users)])
      Key.find_by!(azure_id: subscription["name"])
    end

    # Fills in history a chunk at a time, newest first: two months of days so the
    # pages are useful straight away, then the hours that alerts need, then older
    # days. Returns true when there's more to do.
    def backfill
      @windows_left = BACKFILL_WINDOWS
      today = @now.beginning_of_day
      first_key = Key.minimum(:azure_created_at)&.utc || today
      oldest = [
        first_key.beginning_of_day,
        today - SiteSetting.discourse_apim_history_days.days,
      ].max
      oldest_hour = [first_key, @now - Usage::HOURLY_RETENTION].max.beginning_of_hour

      return true if !backfill_days([oldest, today - FIRST_DAYS.days].max)
      note_older_last_calls
      if !walk_back("hourly_from", oldest_hour, 1.hour) { |time| usage(time, hourly: true) }
        return true
      end
      PluginStore.set(STORE, "history_ready", true)
      return true if !backfill_days(oldest)

      note_older_last_calls
      false
    rescue AzureAPIMError => e
      # We keep a note of how far we've got, so it carries on from there next time
      self.class.note_error(e) if !e.throttled?
      true
    end

    def usage(from, hourly:)
      to = from + (hourly ? 1.hour : 1.day)
      ids = Key.pluck(:azure_id, :id).to_h

      rows =
        @azure
          .usage_by_subscription_between(from: from, to: to)
          .filter_map do |report|
            key_id = ids[report["subscriptionId"].to_s.split("/").last]
            next if !key_id || report["callCountTotal"].to_i.zero?

            Usage::COUNTS
              .transform_values { |field| report[field].to_i }
              .merge(
                "key_id" => key_id,
                "hourly" => hourly,
                "starts_at" => from,
                "average_ms" => report["apiTimeAvg"],
              )
          end

      return if rows.empty?

      note_last_calls(rows, from, to) if hourly
      Usage.upsert_all(rows, unique_by: %i[key_id hourly starts_at])
    end

    private

    def catalogue_stale?
      synced_at = PluginStore.get(STORE, "catalogue_synced_at")
      synced_at.blank? || Time.zone.parse(synced_at) < @now - CATALOGUE_CACHE_TIME
    end

    # The start of each day or hour in a period
    def windows(from, to, step)
      Enumerator.produce(from) { |time| time + step }.take_while { |time| time < to }
    end

    # Azure only gives us totals, so if one has gone up there was a call since we last looked
    def note_last_calls(rows, from, to)
      before = Usage.hourly.where(starts_at: from).group(:key_id).calls_by_group
      called =
        rows.select { |row| row.values_at(*Usage::COUNTS.keys).sum > before[row["key_id"]].to_i }
      called_at = [to, @now].min

      Key
        .where(id: called.map { |row| row["key_id"] })
        .where("last_called_at IS NULL OR last_called_at < ?", called_at)
        .update_all(last_called_at: called_at)
    end

    # For keys last used before our hourly history starts, to the nearest day
    def note_older_last_calls
      Key
        .where(last_called_at: nil)
        .joins(:usages)
        .group(:id)
        .maximum("discourse_apim_usages.starts_at")
        .each { |id, day| Key.where(id: id).update_all(last_called_at: day) }
    end

    def backfill_days(oldest)
      walk_back("daily_from", oldest, 1.day) { |time| usage(time, hourly: false) }
    end

    # Returns true once we've got back to the oldest
    def walk_back(name, oldest, step)
      saved = PluginStore.get(STORE, name)
      from = saved ? Time.zone.parse(saved) : [@now.beginning_of_day, oldest].max
      from = @now.beginning_of_hour if !saved && step == 1.hour

      while from > oldest
        return false if @windows_left.zero?
        @windows_left -= 1

        from -= step
        yield from
        PluginStore.set(STORE, name, from.iso8601)
      end

      PluginStore.set(STORE, name, from.iso8601) if !saved
      true
    end

    # Makes our table match what Azure has, without touching our own columns
    def replace(model, rows)
      model.transaction do
        model.where.not(azure_id: rows.map { |row| row[:azure_id] }).delete_all
        upsert(model, rows)
      end
    end

    def upsert(model, rows)
      model.upsert_all(rows, unique_by: :azure_id) if rows.any?
    end

    def api_attributes(api)
      properties = api["properties"]

      {
        azure_id: api["name"],
        name: properties["displayName"].presence || api["name"],
        description: properties["description"],
        key_header: properties.dig("subscriptionKeyParameterNames", "header"),
        base_url: [gateway_url, properties["path"].presence].compact.join("/"),
      }
    end

    def plan_attributes(product)
      properties = product["properties"]
      limits = self.class.policy_limits(@azure.product_policy(product: product["name"]))

      {
        azure_id: product["name"],
        name: properties["displayName"].presence || product["name"],
        description: properties["description"],
        self_service: properties["approvalRequired"] == false,
        published: properties["state"] == "published",
        api_ids: @azure.list_apis_for_product(product: product["name"]).map { |api| api["name"] },
        quota_calls: nil,
        quota_seconds: nil,
        rate_calls: nil,
        rate_seconds: nil,
      }.merge(limits)
    end

    def gateway_url
      SiteSetting.discourse_apim_gateway_url.presence&.chomp("/") ||
        "https://#{SiteSetting.discourse_apim_azure_service_name}.azure-api.net"
    end

    def key_attributes(subscription, users)
      properties = subscription["properties"]
      scope = properties["scope"].to_s
      azure_user_id = properties["ownerId"].to_s.split("/").last
      azure_user = users[azure_user_id&.downcase]&.fetch("properties", nil) || {}

      {
        azure_id: subscription["name"],
        display_name: properties["displayName"],
        state: properties["state"],
        plan_azure_id: scope[%r{/products/([^/]+)\z}, 1],
        api_azure_id: scope[%r{/apis/([^/]+)\z}, 1],
        azure_user_id: azure_user_id,
        azure_user_name:
          azure_user.values_at("firstName", "lastName").compact_blank.join(" ").presence,
        azure_user_email: azure_user["email"],
        azure_created_at: properties["startDate"] || properties["createdDate"],
      }
    end
  end
end
