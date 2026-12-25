# frozen_string_literal: true

module DiscourseApim
  class AzureApim
    class Error < StandardError
      attr_reader :code, :retry_after

      # retry_after is how many seconds Azure asked us to wait, if it did
      def initialize(msg, code = nil, retry_after: nil)
        @code = code
        @retry_after = retry_after
        super(msg)
      end
    end

    # When there are no logs, or we aren't allowed to read them, so there's no point trying again
    # until somebody has changed something in Azure
    class LogsError < Error
    end

    MANAGEMENT_URL = "https://management.azure.com"
    MANAGEMENT_AUDIENCE = "https://management.azure.com/"

    # Azure Monitor, where the gateway's logs are. Older Microsoft Entra tenants only know
    # it by its old name, so that's what we have to ask for an access token for.
    LOGS_URL = "https://api.loganalytics.azure.com/v1"
    LOGS_AUDIENCE = "https://api.loganalytics.io"

    # In seconds. Azure is normally quick, but adding up a busy service's calls can be slow.
    TIMEOUT = 30
    USAGE_TIMEOUT = 180

    # Azure won't send more than this for one query. Discourse stops at 5 MB unless it's told.
    MOST_DATA = 100.megabytes

    # Azure only allows about 100 reports a minute, then says how long to wait
    MOST_WAITS = 5

    # In milliseconds. Somebody who hangs up after waiting this long hasn't had an answer.
    SLOW = 1000
    GAVE_UP = 10_000

    # We say what to do about these, or expect them, so they'd only be noise in the site's log
    EXPECTED_ERRORS = %w[ResourceNotFound InsufficientAccessError SubscriptionRequestsThrottled]

    # Azure and the CLI both hand out tokens with at least 5 minutes left
    TOKEN_CACHE_TIME = 4.minutes

    def initialize(
      service_name:,
      subscription_id:,
      resource_group_name:,
      tenant_id: nil,
      client_id: nil,
      client_secret: nil
    )
      @tenant_id = tenant_id
      @client_id = client_id
      @client_secret = client_secret
      @resource_id =
        "/subscriptions/#{subscription_id}/resourceGroups/#{resource_group_name}/providers/Microsoft.ApiManagement/service/#{service_name}"
      @base_url = "#{MANAGEMENT_URL}#{@resource_id}"
    end

    def self.instance
      config = {
        # Use SiteSetting.get to raise an error if the setting isn't set
        service_name: SiteSetting.get("discourse_apim_azure_service_name"),
        subscription_id: SiteSetting.get("discourse_apim_azure_subscription_id"),
        resource_group_name: SiteSetting.get("discourse_apim_azure_resource_group_name"),
        tenant_id: SiteSetting.get("discourse_apim_azure_tenant_id"),
        client_id: SiteSetting.get("discourse_apim_azure_client_id"),
        client_secret: SiteSetting.get("discourse_apim_azure_client_secret"),
      }

      # Picks up changes to the settings without a restart. These two are kept together, as other
      # threads use them too.
      last_config, last_instance = @latest
      return last_instance if last_config == config

      new(**config).tap { |instance| @latest = [config, instance] }
    end

    # The direct APIM management API (and its shared access signature keys) was retired in
    # March 2025, so we authenticate against the Azure Resource Manager API instead. Sites
    # hosted outside Azure use the client secret of an app registration. Inside it, we use an
    # access token from the VM's managed identity:
    # https://learn.microsoft.com/en-us/entra/identity/managed-identities-azure-resources/how-to-use-vm-token#get-a-token-using-http
    #
    # Both the instance metadata service and the CLI cache the token they return until shortly
    # before it expires, so it's fine to call this on every request rather than caching it
    # ourselves.
    def get_access_token(audience = MANAGEMENT_AUDIENCE)
      return access_token_from_client_secret(audience) if @client_secret.present?
      return access_token_from_cli(audience) if @use_cli

      token =
        begin
          access_token_from_managed_identity(audience)
        rescue *DiscourseApim::OutsideRequest::ERRORS
          # There's no metadata service to talk to outside of an Azure VM (eg. local dev).
          nil
        end

      return token if token

      # Either there's no metadata service, or it has no identity to give us a token for.
      # Fall back to the Azure CLI, and if that works remember to do so next time so we don't
      # pay the metadata service's connection timeout on every request. In production there's
      # no CLI, so a blip in the metadata service must not stop us trying it again.
      access_token_from_cli(audience).tap { @use_cli = true }
    end

    def cached_access_token(audience)
      @access_tokens ||= {}
      token, cached_at = @access_tokens[audience]

      if !token || cached_at < TOKEN_CACHE_TIME.ago
        token = get_access_token(audience)
        @access_tokens[audience] = [token, Time.now]
      end

      token
    end

    # https://learn.microsoft.com/en-us/entra/identity-platform/v2-oauth2-client-creds-grant-flow
    def access_token_from_client_secret(audience)
      url =
        UrlHelper.encode_and_parse(
          "https://login.microsoftonline.com/#{@tenant_id}/oauth2/v2.0/token",
        )

      request = FinalDestination::HTTP::Post.new(url)
      request.set_form_data(
        "grant_type" => "client_credentials",
        "client_id" => @client_id,
        "client_secret" => @client_secret,
        "scope" => "#{audience.chomp("/")}/.default",
      )

      response = send_to_azure(url, request, TIMEOUT)

      json =
        begin
          JSON.parse(response.body)
        rescue JSON::ParserError
          {}
        end

      json["access_token"].presence ||
        raise(
          Error.new(
            "Azure didn't accept the tenant ID, client ID and client secret: " \
              "#{json["error_description"].to_s.lines.first.to_s.strip.presence || "status #{response.code}"}",
          ),
        )
    end

    # Returns nil rather than raising if this doesn't look like a VM with a managed identity,
    # so the caller can fall back to the CLI.
    def access_token_from_managed_identity(audience = MANAGEMENT_AUDIENCE)
      url =
        UrlHelper.encode_and_parse(
          "http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=#{audience}",
        )

      request = FinalDestination::HTTP::Get.new(url)
      request["Metadata"] = "true"

      # It's a private address, which Discourse won't connect to unless we say exactly which one
      response =
        FinalDestination::HTTP.start(
          url.host,
          url.port,
          ipaddr: url.host,
          open_timeout: 1,
          read_timeout: 5,
        ) { |http| http.request(request) }

      return nil unless response.is_a?(Net::HTTPSuccess)

      JSON.parse(response.body)["access_token"].presence
    rescue JSON::ParserError
      nil
    end

    def access_token_from_cli(audience)
      # Not running on a VM with a managed identity - fall back to the Azure CLI, eg. for local dev
      output =
        begin
          `az account get-access-token --resource #{audience} 2>/dev/null`
        rescue Errno::ENOENT
          ""
        end

      token =
        begin
          JSON.parse(output)["accessToken"].presence
        rescue JSON::ParserError
          nil
        end

      if token.nil?
        raise Error.new(
                "Could not get an Azure access token for #{audience}. On an Azure VM this comes from the managed " \
                  "identity, which needs an RBAC role assignment (eg. API Management Service " \
                  "Contributor) on the resource group. Elsewhere (eg. local development) install the " \
                  "Azure CLI and run `az login`.",
              )
      end

      token
    end

    # Set follow_pages for list endpoints that can return more than one page, to get every
    # page's results. Otherwise a response with another page raises, so we notice.
    def request(
      method,
      endpoint,
      params: {},
      body: nil,
      headers: {},
      follow_pages: false,
      timeout: TIMEOUT
    )
      params["api-version"] = "2022-08-01"

      url = UrlHelper.encode_and_parse("#{@base_url}/#{endpoint}")
      url.query = params.map { |k, v| "#{k}=#{ERB::Util.url_encode(v)}" }.join("&")

      results = []

      loop do
        json = perform(method, url, endpoint, body, timeout, headers: headers)

        # Azure sends an empty nextLink, rather than none, on the last page of some endpoints
        next_link = json["nextLink"].presence

        unless follow_pages
          raise Error.new "DEVELOPER ERROR: need to handle nextLink for #{endpoint}" if next_link

          return json["value"] || json
        end

        # An empty list is fine, but no list at all doesn't mean there's nothing there
        results.concat(
          json["value"] || raise(Error.new("Azure's response for #{endpoint} had no list in it")),
        )
        return results unless next_link

        url = URI.parse(next_link)

        # Don't send our access token anywhere but Azure Resource Manager
        if url.host != URI.parse(@base_url).host
          raise Error.new "Unexpected nextLink host #{url.host} for #{endpoint}"
        end
      end
    end

    def perform(method, url, endpoint, body, timeout, audience: MANAGEMENT_AUDIENCE, headers: {})
      request = FinalDestination::HTTP.const_get(method.capitalize).new(url, headers)
      request["Authorization"] = "Bearer #{cached_access_token(audience)}"
      # Without this, policies come back as bare XML
      request["Accept"] = "application/json"

      if body
        request["Content-Type"] = "application/json"
        request.body = body
      end

      response = send_to_azure(url, request, timeout)

      json =
        begin
          # Some actions, like replacing a key, succeed without returning anything
          response.body.present? ? JSON.parse(response.body) : {}
        rescue JSON::ParserError
          # Such as a web page from a proxy
          { "error" => {} }
        end

      if json["error"] || !response.is_a?(Net::HTTPSuccess)
        error = json["error"] || {}
        if EXPECTED_ERRORS.exclude?(error["code"])
          Rails.logger.error(
            "AzureApim #{method.upcase} #{endpoint} failed: #{response.code} #{response.body}",
          )
        end

        # Azure reports which field was wrong in error.details - without it
        # the top level message is just "One or more fields contain incorrect values:"
        details =
          (error["details"] || []).map { |d| [d["target"], d["message"]].compact.join(": ") }

        # For the logs, the actual reason is inside one or more layers of general ones
        inner = error["innererror"]
        inner = inner["innererror"] while inner&.key?("innererror")
        details << inner["message"].to_s if inner

        details = details.reject { |d| d.empty? }.join("; ")
        message =
          error["message"] ||
            "Azure returned an error without an explanation (status #{response.code})"
        message = "#{message} (#{details})" unless details.empty?

        raise Error.new(message, error["code"], retry_after: response["Retry-After"]&.to_i)
      end

      json
    end

    def send_to_azure(url, request, timeout)
      DiscourseApim::OutsideRequest.start(url, timeout:, max_body_bytes: MOST_DATA) do |http|
        http.request(request)
      end
    rescue *DiscourseApim::OutsideRequest::ERRORS => e
      raise Error.new "Could not connect to Azure: #{e.message}"
    end

    def list_products
      request(:get, "products", follow_pages: true)
    end

    def list_apis
      # Without this we'd know an API's version, but not where it goes in a call
      request(:get, "apis", params: { expandApiVersionSet: true }, follow_pages: true)
    end

    # The API's OpenAPI document. Azure can only make one for REST APIs.
    def api_definition(api:)
      params = { export: true, format: "openapi+json" }
      request(:get, "apis/#{api}", params: params).dig("properties", "value")
    end

    def list_apis_for_product(product:)
      request(:get, "products/#{product}/apis", follow_pages: true)
    end

    # The XML of the product's policy, or nil if it doesn't have one
    def product_policy(product:)
      request(:get, "products/#{product}/policies/policy", params: { format: "xml" }).dig(
        "properties",
        "value",
      )
    rescue Error => e
      raise if e.code != "ResourceNotFound"
    end

    def list_users
      request(:get, "users", follow_pages: true)
    end

    def list_subscriptions
      request(:get, "subscriptions", follow_pages: true)
    end

    # nil if there's no such user
    def find_user(user:)
      request(:get, "users/#{user}")
    rescue Error => e
      raise if e.code != "ResourceNotFound"
    end

    # nil if there's no such user. Azure allows only one user per email address.
    def find_user_by_email(email:)
      quoted = email.gsub("'", "''")

      request(:get, "users", params: { "$filter": "email eq '#{quoted}'" }).find do |user|
        user.dig("properties", "email").to_s.casecmp?(email)
      end
    end

    def list_subscriptions_for_user(user:)
      request(:get, "users/#{user}/subscriptions")
    end

    def create_or_update_user(user:, email:, first_name:, last_name:)
      body = { properties: { email: email, firstName: first_name, lastName: last_name } }

      request(:put, "users/#{user}", body: JSON.generate(body))
    end

    # nil if there's no such subscription
    def find_subscription(sid:)
      request(:get, "subscriptions/#{sid}")
    rescue Error => e
      raise if e.code != "ResourceNotFound"
    end

    # If there's already one with this ID, Azure changes it instead of making another
    def create_subscription_to_product(sid:, user:, product:, email:)
      body = {
        properties: {
          # Azure APIM rejects display names over 100 characters. Product names
          # plus a group's placeholder email can exceed that, so truncate.
          displayName: "#{product} #{email}".truncate(100),
          scope: "/products/#{product}",
          ownerId: "/users/#{user}",
          # Products that require approval (the paid ones) create their
          # subscriptions in the "submitted" state, which cannot call the
          # product's APIs. The admin clicking "Sign up" is the approval,
          # so create the subscription already active.
          state: "active",
        },
      }

      request(:put, "subscriptions/#{sid}", body: JSON.generate(body))
    end

    # Its keys stay the same, so nothing that uses them has to change
    def move_subscription(sid:, product:)
      change_subscription(sid, scope: "/products/#{product}")
    end

    # Its keys only work while it's "active". Azure can email whoever it thinks has them, but only
    # if we ask it to.
    def change_subscription_state(sid:, state:)
      change_subscription(sid, state: state)
    end

    def show_api_keys(sid:)
      request(:post, "subscriptions/#{sid}/listSecrets")
    end

    def replace_key(sid:, slot:)
      request(:post, "subscriptions/#{sid}/regenerate#{slot.capitalize}Key")
    end

    # When the first call in the logs was made. Azure says there are none, rather than that
    # we're not allowed to see them, so having none is an error.
    def first_logged_call
      time =
        query_logs("ApiManagementGatewayLogs | summarize first_call = min(TimeGenerated)").dig(
          0,
          "first_call",
        )
      raise LogsError.new(I18n.t("discourse_apim.errors.logs_missing")) if time.nil?

      Time.iso8601(time)
    end

    # Calls made with each key between two times, by UTC day or hour. They usually take a
    # minute or two to appear, and now and then appear twice. If the caller hung up there's
    # no response code, and Azure's own figures count that as successful, so we do too.
    def usage(from:, to:, hourly:)
      query_logs(<<~KQL)
        ApiManagementGatewayLogs
        | where TimeGenerated >= datetime(#{from.utc.iso8601}) and TimeGenerated < datetime(#{to.utc.iso8601})
        | where isnotempty(ApimSubscriptionId)
        | distinct CorrelationId, TimeGenerated, ApimSubscriptionId, ResponseCode, TotalTime
        | summarize
            calls = count(),
            success = countif(ResponseCode < 400),
            blocked = countif(ResponseCode in (401, 403, 429)),
            failed = countif(ResponseCode >= 500),
            average_ms = avg(TotalTime),
            last_call = max(TimeGenerated)
          by key = ApimSubscriptionId, starts_at = bin(TimeGenerated, #{hourly ? "1h" : "1d"})
        | extend other = calls - success - blocked - failed
      KQL
    end

    # Calls that went wrong between two times, by UTC day, endpoint, response code and, if
    # Azure turned them away itself, the reason. A code of 0 means the caller hung up first.
    def call_errors(from:, to:)
      query_logs(<<~KQL)
        ApiManagementGatewayLogs
        | where TimeGenerated >= datetime(#{from.utc.iso8601}) and TimeGenerated < datetime(#{to.utc.iso8601})
        | where isnotempty(ApimSubscriptionId) and (ResponseCode >= 400 or ResponseCode == 0)
        | distinct CorrelationId, TimeGenerated, ApimSubscriptionId, ApiId, OperationId, ResponseCode, LastErrorReason
        | summarize calls = count(), last_at = max(TimeGenerated)
          by key = ApimSubscriptionId, starts_at = bin(TimeGenerated, 1d), api = ApiId, operation = OperationId, code = ResponseCode, reason = LastErrorReason
      KQL
    end

    # Calls to each endpoint between two times, by key and UTC day, whether or not they worked
    def endpoint_calls(from:, to:)
      query_logs(<<~KQL)
        ApiManagementGatewayLogs
        | where TimeGenerated >= datetime(#{from.utc.iso8601}) and TimeGenerated < datetime(#{to.utc.iso8601})
        | where isnotempty(ApimSubscriptionId)
        | distinct CorrelationId, TimeGenerated, ApimSubscriptionId, ApiId, OperationId
        | summarize calls = count()
          by key = ApimSubscriptionId, starts_at = bin(TimeGenerated, 1d), api = ApiId, operation = OperationId
      KQL
    end

    # Calls to each API between two times, by UTC day, and how the API did. Leaves out ones made
    # without a key, as Azure turns those away before they get to it.
    def api_usage(from:, to:)
      query_logs(<<~KQL)
        ApiManagementGatewayLogs
        | where TimeGenerated >= datetime(#{from.utc.iso8601}) and TimeGenerated < datetime(#{to.utc.iso8601})
        | where isnotempty(ApimSubscriptionId)
        | distinct CorrelationId, TimeGenerated, ApimSubscriptionId, ApiId, ResponseCode, TotalTime
        | extend is_failure = ResponseCode >= 500 or (ResponseCode == 0 and TotalTime >= #{GAVE_UP})
        | summarize
            calls = count(),
            failed = countif(is_failure),
            slow = countif(TotalTime >= #{SLOW}),
            keys_used = count_distinct(ApimSubscriptionId),
            keys_failed = count_distinctif(ApimSubscriptionId, is_failure),
            average_ms = avg(TotalTime)
          by api = ApiId, starts_at = bin(TimeGenerated, 1d)
      KQL
    end

    # Pairs of keys that mostly call from the same IP addresses, and the share of their calls
    # that do. Lots of unrelated keys can use the same address, such as a cloud provider's or a
    # hospital network's, so it leaves out any that more than three do. The comparing is done in
    # Azure, so that we never see the addresses.
    def matching_keys(from:)
      query_logs(<<~KQL)
        let calls = ApiManagementGatewayLogs
        | where TimeGenerated >= datetime(#{from.utc.iso8601})
        | where isnotempty(ApimSubscriptionId) and CallerIpAddress !in ("", "0.0.0.0")
        | summarize calls = count() by key = ApimSubscriptionId, place = CallerIpAddress;
        let totals = calls | summarize total = sum(calls) by key | where total >= 10;
        let few_keys = calls | summarize keys = count() by place | where keys between (2 .. 3) | project place;
        let shares = calls
        | where place in (few_keys)
        | join kind=inner totals on key
        | project key, place, share = todouble(calls) / total;
        shares
        | join kind=inner (shares) on place
        | where strcmp(key, key1) < 0
        | summarize share = sum(min_of(share, share1)) by key, other = key1
        | where share >= 0.5
      KQL
    end

    # Rows from a query over this service's own logs. They get there through a diagnostic
    # setting on the service, and reading them needs a role that nothing else here does.
    # https://learn.microsoft.com/en-us/azure/azure-monitor/logs/api/azure-resource-queries
    def query_logs(query)
      url = URI.parse("#{LOGS_URL}#{@resource_id}/query")
      body = JSON.generate(query: query)
      json = perform(:post, url, "logs", body, USAGE_TIMEOUT, audience: LOGS_AUDIENCE)

      # A workspace that's never had any logs has nothing to send back
      table =
        json["tables"]&.first || raise(LogsError.new(I18n.t("discourse_apim.errors.logs_missing")))
      names = table["columns"].map { |column| column["name"] }
      table["rows"].map { |row| names.zip(row).to_h }
    rescue Error => e
      # Azure doesn't say what to do about either of these
      if e.code == "InsufficientAccessError"
        raise LogsError.new(I18n.t("discourse_apim.errors.logs_forbidden"), e.code)
      elsif e.message.include?("Failed to resolve table")
        raise LogsError.new(I18n.t("discourse_apim.errors.logs_missing"), e.code)
      end

      raise
    end

    # Calls made with each key in one day or hour, from API Management's built-in reports. For
    # sites that can't read the logs, until Microsoft turns the reports off on 15 March 2027.
    # https://learn.microsoft.com/en-us/rest/api/apimanagement/reports
    def reported_usage(from:, to:)
      report("bySubscription", from, to).map do |row|
        reported_calls(row, key: row["subscriptionId"].split("/").last, starts_at: from.utc.iso8601)
      end
    end

    # The same for one key, by UTC day or hour. They count from "from", so it has to start one.
    def reported_history(key:, from:, to:, hourly:)
      rows =
        report("byTime", from, to, only: { subscriptionId: key }, interval: hourly ? "PT1H" : "P1D")
      rows.map { |row| reported_calls(row, key: key, starts_at: row["timestamp"]) }
    end

    # Calls to each API in one day, and how long they took. What the reports count as failed
    # includes calls that weren't valid, so they can't say how the API did.
    def reported_api_usage(from:, to:)
      report("byApi", from, to).map do |row|
        reported_api_calls(row, api: row["apiId"].split("/").last, starts_at: from.utc.iso8601)
      end
    end

    # The same for one API, by UTC day
    def reported_api_history(api:, from:, to:)
      rows = report("byTime", from, to, only: { apiId: api }, interval: "P1D")
      rows.map { |row| reported_api_calls(row, api: api, starts_at: row["timestamp"]) }
    end

    private

    def change_subscription(sid, properties)
      body = JSON.generate(properties: properties)
      # Azure won't change one without this, which means whatever state it's in
      headers = { "If-Match" => "*" }

      request(:patch, "subscriptions/#{sid}", body: body, headers: headers)
    end

    def report(name, from, to, only: {}, **params)
      # It can only be asked for times up to and including the last one, in whole seconds
      last = to - 1.second
      return [] if last < from

      first, last =
        [from, last].map { |time| "datetime'#{time.utc.strftime("%Y-%m-%dT%H:%M:%S")}'" }
      filter = "timestamp ge #{first} and timestamp le #{last}"
      only.each { |field, id| filter += " and #{field} eq '#{id.gsub("'", "''")}'" }
      waits = 0

      begin
        request(
          :get,
          "reports/#{name}",
          params: {
            "$filter": filter,
            **params,
          },
          follow_pages: true,
          timeout: USAGE_TIMEOUT,
        ).select { |row| row["callCountTotal"].to_i > 0 }
      rescue Error => e
        raise if !e.retry_after || (waits += 1) > MOST_WAITS
        sleep(e.retry_after.clamp(1, 60))
        retry
      end
    end

    # As they'd come from the logs, except that we only know which day or hour the last call was in
    def reported_calls(row, key:, starts_at:)
      {
        "key" => key,
        "starts_at" => starts_at,
        "success" => row["callCountSuccess"].to_i,
        "blocked" => row["callCountBlocked"].to_i,
        "failed" => row["callCountFailed"].to_i,
        "other" => row["callCountOther"].to_i,
        "average_ms" => row["apiTimeAvg"],
        "last_call" => starts_at,
      }
    end

    def reported_api_calls(row, api:, starts_at:)
      {
        "api" => api,
        "starts_at" => starts_at,
        "calls" => row["callCountTotal"],
        "average_ms" => row["apiTimeAvg"],
      }
    end
  end
end
