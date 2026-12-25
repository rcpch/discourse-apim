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
    # How far back to go the first time, if we're using Azure's reports instead of the logs
    REPORTS_FROM = 3.years

    # There are keys and plans to show, even if there's no usage yet
    def self.keys_synced_at
      stored_time("keys_synced_at")
    end

    # We know about every call up to here
    def self.last_synced_at
      stored_time("last_synced_at")
    end

    # and since here, which is as far back as Azure's figures went when we first read them
    def self.known_from
      stored_time("known_from")
    end

    # What's stopping us reading the logs, if we're using Azure's reports instead. Those don't
    # say why calls went wrong, or which endpoints they were to.
    def self.logs_problem
      PluginStore.get(STORE, "logs_problem")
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
      # Another service can have an API with the same ID
      ApiUsage.delete_all
    end

    # Returns whether it worked
    def self.run
      DistributedMutex.synchronize("discourse-apim-sync", validity: 15.minutes) do
        new.keys_and_usage
        PluginStore.remove(STORE, "last_error")
      end
      true
    rescue AzureApim::Error => e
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

    def initialize(azure: AzureApim.instance, now: Time.now.utc)
      @azure = azure
      @now = now.utc
    end

    # Plans and APIs rarely change, and need a few calls each
    def catalogue
      apis = @azure.list_apis.reject { |api| api["name"].include?(";rev=") }
      replace(Api, apis.map { |api| api_attributes(api) })
      # If they've all gone it's more likely a fault, and we might not be able to get these again
      ApiUsage.where.not(api_azure_id: Api.select(:azure_id)).delete_all if apis.any?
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
        raise AzureApim::Error.new("Azure says there are no subscriptions")
      end

      # Or move one to another plan or turn one off, and the answer would have how it was before
      changed =
        Key.where(plan_changed_at: @now..).or(Key.where(state_changed_at: @now..)).pluck(:azure_id)
      current =
        subscriptions.reject do |subscription|
          [BuiltInKey::AZURE_ID, *changed].include?(subscription["name"])
        end
      rows = current.map { |subscription| key_attributes(subscription, users) }
      before = keys_by_azure_id
      replace(Key, rows, known: Key.where(id: known).where.not(azure_id: changed))
      [Usage, CallError, EndpointUsage, Alert, Note, OwnerNotice, IdleCheck].each do |model|
        model.where.not(key_id: Key.select(:id)).delete_all
      end
      ReviewableApimPlanRequest.close_for_deleted_keys
      OwnerNotice.resolve_finished
      IdleCheck.resolve_finished
      Owners.new(users.values).update
      after = keys_by_azure_id
      note_moves(before, after)
      # They're all new to us the first time
      TeamNotice.changed_in_azure(before, after) if self.class.keys_synced_at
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

    # Azure doesn't say when, but this is within a few minutes
    def note_moves(before, after)
      moved = after.select { |id, key| before.key?(id) && !key.same_plan?(before[id]) }
      Key.where(id: moved.values).update_all(plan_changed_at: @now)
    end

    def usage
      unused = Key.where(last_called_at: nil).ids

      begin
        usage_from_logs
      rescue AzureApim::LogsError => e
        usage_from_reports(e)
      end

      Key.where(id: unused).where.not(last_called_at: nil).each(&:announce_first_call)
    end

    def usage_from_logs
      # Goes by when we last read the logs, so once we can, their figures replace the reports'
      read_logs("usage_synced_at", "known_from") do |since|
        fetch_usage(since.beginning_of_day, hourly: false)
        fetch_usage([since, @now - Usage::HOURLY_RETENTION].max.beginning_of_hour, hourly: true)
      end
      PluginStore.set(STORE, "last_synced_at", @now.iso8601)
      PluginStore.remove(STORE, "logs_problem")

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

      read_logs("api_usage_synced_at", "api_usage_known_from") do |since|
        in_batches(since.beginning_of_day, DAYS_AT_ONCE) do |range|
          store_api_usage(@azure.api_usage(**range))
        end
      end
    end

    def usage_from_reports(problem)
      last = self.class.last_synced_at
      since = last ? last - OVERLAP : @now - REPORTS_FROM

      fetch_reports(since.beginning_of_day, Key.all, hourly: false)
      recent = [since, @now - Usage::HOURLY_RETENTION].max.beginning_of_hour
      used = Usage.daily.where(starts_at: recent.beginning_of_day..).select(:key_id)
      noting_new_calls(last) { fetch_reports(recent, Key.where(id: used), hourly: true) }

      # There might not have been any calls the first time
      first = Usage.daily.minimum(:starts_at) if !self.class.known_from
      PluginStore.set(STORE, "known_from", first.iso8601) if first
      PluginStore.set(STORE, "last_synced_at", @now.iso8601)
      PluginStore.set(STORE, "logs_problem", problem.message)

      fetch_api_reports
    rescue AzureApim::Error => e
      Rails.logger.warn("discourse-apim: could not read Azure's reports: #{e.message}")
      # They won't be there for ever, so say what to do about the logs
      raise problem
    end

    # The reports only say how many calls there were in each hour. If there are more than there
    # were at the last update, there's just been one.
    def noting_new_calls(last)
      latest = Usage.hourly.where(starts_at: (@now - 1.hour).beginning_of_hour..).group(:key_id)
      before = latest.calls_by_group
      yield
      return if !last || last < @now - 1.hour

      more = latest.calls_by_group.select { |id, calls| calls > before[id].to_i }
      note_last_calls(more.transform_values { @now.iso8601 })
    end

    def fetch_reports(from, keys, hourly:)
      each_report(
        from,
        keys.pluck(:azure_id),
        length: hourly ? 1.hour : 1.day,
        for_all: ->(**range) { @azure.reported_usage(**range) },
        for_one: ->(key, **range) { @azure.reported_history(key: key, hourly: hourly, **range) },
      ) { |rows| store_usage(rows, hourly: hourly) }
    end

    # Leaves alone what it's already read from the logs, as they say more
    def fetch_api_reports
      synced_at = %w[api_usage_synced_at api_reports_synced_at]
      last = synced_at.filter_map { |name| self.class.stored_time(name) }.max

      each_report(
        (last ? last - OVERLAP : @now - REPORTS_FROM).beginning_of_day,
        Api.pluck(:azure_id),
        length: 1.day,
        for_all: ->(**range) { @azure.reported_api_usage(**range) },
        for_one: ->(api, **range) { @azure.reported_api_history(api: api, **range) },
      ) { |rows| store_api_usage(rows) }
      PluginStore.set(STORE, "api_reports_synced_at", @now.iso8601)
    end

    # Each report has every key or API for one day or hour, or one of them for as many as you
    # like. Azure only allows about 100 a minute, so this goes for whichever needs fewer.
    def each_report(from, ids, length:, for_all:, for_one:)
      starts = ((@now - from) / length).ceil.times.map { |n| from + n * length }

      if starts.size < ids.size
        starts.each { |start| yield for_all.call(from: start, to: [start + length, @now].min) }
      else
        ids.each { |id| yield for_one.call(id, from: from, to: @now) }
      end
    end

    # Everything in the logs the first time, then back to the last update each time after,
    # so an outage doesn't leave a gap
    def read_logs(synced_at, known_from)
      last = self.class.stored_time(synced_at)
      first = (@first_logged_call ||= @azure.first_logged_call) if !last

      yield last ? last - OVERLAP : first

      if first
        # The reports might have gone back further
        first = [first, self.class.stored_time(known_from)].compact.min
        PluginStore.set(STORE, known_from, first.iso8601)
      end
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

    # Always sets every column, so that a day never has some from the logs and some from the
    # reports
    def store_api_usage(rows)
      ids = Api.pluck(:azure_id)
      figures = ApiUsage.column_names - %w[id api_azure_id date]
      rows = rows.select { |row| ids.include?(row["api"]) }

      rows.each_slice(5000) do |slice|
        ApiUsage.upsert_all(
          slice.map do |row|
            {
              "api_azure_id" => row["api"],
              "date" => row["starts_at"],
              **figures.index_with { |name| row[name] },
            }
          end,
          unique_by: %i[api_azure_id date],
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
      rescue AzureApim::Error => e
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
