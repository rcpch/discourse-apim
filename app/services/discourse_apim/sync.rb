# frozen_string_literal: true

module DiscourseApim
  # Keeps our copy of Azure's plans, keys and usage up to date. Only ever reads from Azure.
  class Sync
    STORE = "discourse-apim"
    CATALOGUE_CACHE_TIME = 1.hour
    # Calls usually take a minute or two to appear in the logs, but now and then a few hours
    OVERLAP = 6.hours
    # How much to ask for at once, as Azure limits how much it'll send back
    HOURS_AT_ONCE = 5.days
    DAYS_AT_ONCE = 30.days
    # Every service has this one, for Azure's own test console. It opens every API, so
    # nobody should be able to give it to a customer.
    BUILT_IN_KEY = "master"

    # There are keys and plans to show, even if we can't read the logs
    def self.keys_synced_at
      stored_time("keys_synced_at")
    end

    # We know about every call up to here
    def self.last_synced_at
      stored_time("last_synced_at")
    end

    # and since here, which is as far back as the logs went when we first read them
    def self.known_from
      stored_time("known_from")
    end

    # How far back we know why calls went wrong. That's later than known_from if the plugin
    # couldn't do this when it was first installed, and the logs have moved on since.
    def self.errors_known_from
      stored_time("errors_known_from")
    end

    def self.known?(time)
      from = known_from
      from.present? && from <= time
    end

    # Reports and alerts wait for this, rather than being wrong
    def self.up_to_date?
      last_synced_at.present? && last_synced_at > 2.hours.ago
    end

    def self.last_error
      PluginStore.get(STORE, "last_error")
    end

    # For when the settings are pointed at a different service. The next update forgets any
    # keys it doesn't have, and their usage.
    def self.start_afresh
      PluginStoreRow.where(plugin_name: STORE).delete_all
    end

    # Returns whether it worked
    def self.run
      DistributedMutex.synchronize("discourse-apim-sync", validity: 15.minutes) do
        new.keys_and_usage
        PluginStore.remove(STORE, "last_error")
      end
      true
    rescue AzureAPIMError => e
      Rails.logger.warn("discourse-apim: could not update from Azure: #{e.message}")
      PluginStore.set(STORE, "last_error", e.message.truncate(500))
      false
    ensure
      Dashboard.publish_update
    end

    def self.stored_time(name)
      PluginStore.get(STORE, name)&.then { |time| Time.zone.parse(time) }
    end

    def self.policy_limits(xml)
      return {} if xml.blank?

      document = Nokogiri.XML(xml)
      quota_calls, quota_seconds = calls_and_seconds(document.at_css("inbound > quota"))
      rate_calls, rate_seconds = calls_and_seconds(document.at_css("inbound > rate-limit"))

      {
        quota_calls: quota_calls,
        quota_seconds: quota_seconds,
        rate_calls: rate_calls,
        rate_seconds: rate_seconds,
      }
    end

    # nil if either isn't a number, as they can be one of Azure's named values instead
    def self.calls_and_seconds(policy)
      values = %w[calls renewal-period].map { |name| policy&.[](name).to_s[/\A\d+\z/]&.to_i }
      values if values.all?
    end
    private_class_method :calls_and_seconds

    def initialize(azure: AzureAPIM.instance, now: Time.now.utc)
      @azure = azure
      @now = now.utc
    end

    # Plans and APIs rarely change, and need a few calls each
    def catalogue
      apis = @azure.list_apis.reject { |api| api["name"].include?(";rev=") }
      replace(Api, apis.map { |api| api_attributes(api) })
      definitions(apis)
      replace(Plan, @azure.list_products.map { |product| plan_attributes(product) })
      PluginStore.set(STORE, "catalogue_synced_at", @now.iso8601)
    end

    def keys_and_usage
      catalogue if catalogue_stale?
      keys
      PluginStore.set(STORE, "keys_synced_at", @now.iso8601)
      usage
    end

    def keys
      # Someone could get a key while we're asking, and it wouldn't be in the answer
      known = Key.ids
      users = @azure.list_users.index_by { |user| user["name"].downcase }
      subscriptions = @azure.list_subscriptions
      # More likely a fault than everyone leaving at once, and we'd forget who owns each key
      if subscriptions.empty? && Key.exists?
        raise AzureAPIMError.new("Azure says there are no subscriptions")
      end

      customers = subscriptions.reject { |subscription| subscription["name"] == BUILT_IN_KEY }
      rows = customers.map { |subscription| key_attributes(subscription, users) }
      before = keys_by_azure_id
      replace(Key, rows, known: Key.where(id: known))
      [Usage, CallError, EndpointUsage, Alert, Note].each do |model|
        model.where.not(key_id: Key.select(:id)).delete_all
      end
      Owners.new(users.values).update
      # They're all new to us the first time
      TeamNotice.changed_in_azure(before, keys_by_azure_id) if self.class.keys_synced_at
    end

    def store_key(subscription)
      user = @azure.find_user(user: subscription["properties"]["ownerId"].split("/").last)
      users = user ? { user["name"].downcase => user } : {}
      upsert(Key, [key_attributes(subscription, users)])
      Key.find_by!(azure_id: subscription["name"])
    end

    private

    def keys_by_azure_id
      Key.includes(:plan, :api, :user, :group).index_by(&:azure_id)
    end

    def usage
      unused = Key.where(last_called_at: nil).ids

      read_logs("last_synced_at", "known_from") do |since|
        fetch_usage(since.beginning_of_day, hourly: false)
        fetch_usage([since, @now - Usage::HOURLY_RETENTION].max.beginning_of_hour, hourly: true)
      end

      read_logs("errors_synced_at", "errors_known_from") do |since|
        in_batches(
          [since, @now - CallError::RETENTION].max.beginning_of_day,
          DAYS_AT_ONCE,
        ) { |range| store_call_errors(@azure.call_errors(**range)) }
      end

      read_logs("endpoints_synced_at", "endpoints_known_from") do |since|
        in_batches(
          [since, @now - EndpointUsage::RETENTION].max.beginning_of_day,
          DAYS_AT_ONCE,
        ) { |range| store_endpoint_calls(@azure.endpoint_calls(**range)) }
      end

      Key.where(id: unused).where.not(last_called_at: nil).each(&:announce_first_call)
    end

    # Everything in the logs the first time, then back to the last update each time after,
    # so an outage doesn't leave a gap
    def read_logs(synced_at, known_from)
      last = self.class.stored_time(synced_at)
      first = (@first_logged_call ||= @azure.first_logged_call) if !last

      yield last ? last - OVERLAP : first

      PluginStore.set(STORE, known_from, first.iso8601) if first
      PluginStore.set(STORE, synced_at, @now.iso8601)
    end

    def catalogue_stale?
      synced_at = PluginStore.get(STORE, "catalogue_synced_at")
      synced_at.blank? || Time.zone.parse(synced_at) < @now - CATALOGUE_CACHE_TIME
    end

    def fetch_usage(from, hourly:)
      in_batches(from, hourly ? HOURS_AT_ONCE : DAYS_AT_ONCE) do |range|
        store_usage(@azure.usage(**range, hourly: hourly), hourly: hourly)
      end
    end

    def in_batches(from, length)
      while from < @now
        to = [from + length, @now].min
        yield from: from, to: to
        from = to
      end
    end

    def store_call_errors(rows)
      store(CallError, rows, "idx_discourse_apim_call_errors_unique") do |row|
        {
          api_azure_id: row["api"].to_s,
          operation_azure_id: row["operation"].to_s,
          code: row["code"],
          reason: row["reason"].to_s,
          calls: row["calls"],
          last_at: row["last_at"],
        }
      end
    end

    def store_endpoint_calls(rows)
      store(EndpointUsage, rows, "idx_discourse_apim_endpoint_usages_unique") do |row|
        {
          api_azure_id: row["api"].to_s,
          operation_azure_id: row["operation"].to_s,
          calls: row["calls"],
        }
      end
    end

    # Writes over what we have for the same key and time
    def store(model, rows, index)
      ids = Key.pluck(:azure_id, :id).to_h
      rows = rows.select { |row| ids.key?(row["key"]) }

      rows.each_slice(5000) do |slice|
        model.upsert_all(
          slice.map do |row|
            { key_id: ids[row["key"]], starts_at: row["starts_at"], **yield(row) }
          end,
          unique_by: index,
        )
      end
    end

    def store_usage(rows, hourly:)
      ids = Key.pluck(:azure_id, :id).to_h
      rows = rows.select { |row| ids.key?(row["key"]) }

      rows.each_slice(5000) do |slice|
        Usage.upsert_all(
          slice.map do |row|
            row.slice("starts_at", "average_ms", *Usage::KINDS).merge(
              "key_id" => ids[row["key"]],
              "hourly" => hourly,
            )
          end,
          unique_by: %i[key_id hourly starts_at],
        )
      end

      last_calls = rows.group_by { |row| ids[row["key"]] }
      note_last_calls(last_calls.transform_values { |calls| calls.pluck("last_call").max })
    end

    def note_last_calls(times)
      return if times.empty?

      DB.exec(<<~SQL, ids: times.keys, times: times.values)
        UPDATE discourse_apim_keys AS keys
        SET last_called_at = latest.called_at
        FROM UNNEST(ARRAY[:ids], ARRAY[:times]::timestamp[]) AS latest(id, called_at)
        WHERE keys.id = latest.id
          AND (keys.last_called_at IS NULL OR keys.last_called_at < latest.called_at)
      SQL
    end

    # What each API's endpoints are
    def definitions(apis)
      apis.each do |api|
        # Azure can't make one of these for any other kind
        next if (api["properties"]["type"] || "http") != "http"

        store_definition(api["name"], @azure.api_definition(api: api["name"]))
      rescue AzureAPIMError => e
        Rails.logger.warn("discourse-apim: no definition for #{api["name"]}: #{e.message}")
      end

      ids = Api.select(:azure_id)
      [Definition, Operation].each { |model| model.where.not(api_azure_id: ids).delete_all }
    end

    def store_definition(api_id, document)
      stored = {
        api_azure_id: api_id,
        document: JSON.generate(document),
        parser_version: DefinitionParser::VERSION,
      }
      return if Definition.exists?(stored)

      operations =
        DefinitionParser
          .new(document)
          .operations
          .uniq { |operation| operation[:azure_id] }
          .map { |operation| operation.merge(api_azure_id: api_id) }

      Operation.transaction do
        Definition.upsert(stored, unique_by: :api_azure_id)
        gone =
          Operation.where(api_azure_id: api_id).where.not(azure_id: operations.pluck(:azure_id))
        gone.delete_all
        Operation.upsert_all(operations, unique_by: %i[api_azure_id azure_id]) if operations.any?
      end
    end

    # Makes our table match what Azure has, without touching our own columns
    def replace(model, rows, known: model.all)
      model.transaction do
        known.where.not(azure_id: rows.map { |row| row[:azure_id] }).delete_all
        upsert(model, rows)
      end
    end

    def upsert(model, rows)
      model.upsert_all(rows, unique_by: :azure_id) if rows.any?
    end

    def api_attributes(api)
      properties = api["properties"]
      name = properties["displayName"].presence || api["name"]
      version = properties["apiVersion"].presence
      versioning = (properties["apiVersionSet"] if version) || {}
      scheme = versioning["versioningScheme"]
      path = [gateway_url, properties["path"].presence, (version if scheme == "Segment")]

      {
        azure_id: api["name"],
        name: version && name.exclude?(version) ? "#{name} #{version}" : name,
        description: DefinitionParser.describe(properties["description"]),
        key_header: properties.dig("subscriptionKeyParameterNames", "header"),
        base_url: path.compact.join("/"),
        version_header: ("#{versioning["versionHeaderName"]}: #{version}" if scheme == "Header"),
        version_query: ("#{versioning["versionQueryName"]}=#{version}" if scheme == "Query"),
      }
    end

    def plan_attributes(product)
      properties = product["properties"]
      limits = self.class.policy_limits(@azure.product_policy(product: product["name"]))

      {
        azure_id: product["name"],
        name: properties["displayName"].presence || product["name"],
        # Its name is an h4 on the page
        description: DefinitionParser.describe(properties["description"], top: 5),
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
        # Not the start date, which has no time. Limits reset at the time the key was created.
        azure_created_at: properties["createdDate"] || properties["startDate"],
      }
    end
  end
end
