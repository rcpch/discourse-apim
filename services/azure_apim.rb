require "net/http"
require "json"


class AzureAPIMError < StandardError
  attr_reader :code

  def initialize(msg, code=nil)
    @code = code
    super(msg)
  end
end

class AzureAPIM
  # The ARM APIs we call are normally quick, but the usage reports aggregate a
  # lot of analytics data and can be slow to respond. Net::HTTP's defaults are
  # 60s for both, and we'd rather fail faster than that for everything except
  # the usage report.
  DEFAULT_OPEN_TIMEOUT = 10
  DEFAULT_READ_TIMEOUT = 30
  USAGE_READ_TIMEOUT = 180

  def initialize(service_name:, subscription_id:, resource_group_name:)
    @base_url = "https://management.azure.com/subscriptions/#{subscription_id}/resourceGroups/#{resource_group_name}/providers/Microsoft.ApiManagement/service/#{service_name}"
  end

  def self.instance
    config = {
      # Use SiteSetting.get to raise an error if the setting isn't set
      service_name: SiteSetting.get('discourse_apim_azure_service_name'),
      subscription_id: SiteSetting.get('discourse_apim_azure_subscription_id'),
      resource_group_name: SiteSetting.get('discourse_apim_azure_resource_group_name'),
    }

    @@instance ||= AzureAPIM.new(**config)
  end

  # The direct APIM management API (and its shared access signature keys) was retired in
  # March 2025, so we authenticate against the Azure Resource Manager API instead, using an
  # access token from the VM's managed identity:
  # https://learn.microsoft.com/en-us/entra/identity/managed-identities-azure-resources/how-to-use-vm-token#get-a-token-using-http
  #
  # Both the instance metadata service and the CLI cache the token they return until shortly
  # before it expires, so it's fine to call this on every request rather than caching it
  # ourselves.
  def get_access_token
    return access_token_from_cli if @use_cli

    token = begin
      access_token_from_managed_identity
    rescue SystemCallError, SocketError, Net::OpenTimeout, Net::ReadTimeout
      # There's no metadata service to talk to outside of an Azure VM (eg. local dev).
      nil
    end

    return token if token

    # Either there's no metadata service, or it has no identity to give us a token for.
    # Fall back to the Azure CLI, and if that works remember to do so next time so we don't
    # pay the metadata service's connection timeout on every request. In production there's
    # no CLI, so a blip in the metadata service must not stop us trying it again.
    access_token_from_cli.tap { @use_cli = true }
  end

  # Returns nil rather than raising if this doesn't look like a VM with a managed identity,
  # so the caller can fall back to the CLI.
  def access_token_from_managed_identity
    url = UrlHelper.encode_and_parse("http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=https://management.azure.com/")

    request = Net::HTTP::Get.new(url)
    request['Metadata'] = 'true'

    response = Net::HTTP.start(url.host, url.port, :open_timeout => 1, :read_timeout => 5) do |http|
      http.request(request)
    end

    return nil unless response.is_a?(Net::HTTPSuccess)

    JSON.parse(response.body)['access_token'].presence
  rescue JSON::ParserError
    nil
  end

  def access_token_from_cli
    # Not running on a VM with a managed identity - fall back to the Azure CLI, eg. for local dev
    output = begin
      `az account get-access-token --resource https://management.azure.com/ 2>/dev/null`
    rescue Errno::ENOENT
      ""
    end

    token = begin
      JSON.parse(output)['accessToken'].presence
    rescue JSON::ParserError
      nil
    end

    if token.nil?
      raise AzureAPIMError.new(
        "Could not get an Azure access token. On an Azure VM this comes from the managed " \
        "identity, which needs an RBAC role assignment (eg. API Management Service " \
        "Contributor) on the resource group. Elsewhere (eg. local development) install the " \
        "Azure CLI and run `az login`."
      )
    end

    token
  end

  # Set follow_pages for list endpoints that can return more than one page, to get every
  # page's results. Otherwise a response with another page raises, so we notice.
  def request(method, endpoint, params: {}, body: nil, follow_pages: false, read_timeout: DEFAULT_READ_TIMEOUT)
    params['api-version'] = '2022-08-01'

    url = UrlHelper.encode_and_parse("#{@base_url}/#{endpoint}")
    url.query = params.map { |k, v| "#{k}=#{ERB::Util.url_encode(v)}" }.join("&")

    results = []

    loop do
      json = perform(method, url, endpoint, body, read_timeout)

      # Azure sends an empty nextLink, rather than none, on the last page of some endpoints
      next_link = json['nextLink'].presence

      unless follow_pages
        raise AzureAPIMError.new "DEVELOPER ERROR: need to handle nextLink for #{endpoint}" if next_link

        return json['value'] || json
      end

      results.concat(json['value'] || [])
      return results unless next_link

      url = URI.parse(next_link)

      # Don't send our access token anywhere but Azure Resource Manager
      if url.host != URI.parse(@base_url).host
        raise AzureAPIMError.new "Unexpected nextLink host #{url.host} for #{endpoint}"
      end
    end
  end

  def perform(method, url, endpoint, body, read_timeout)
    request = method.new(url)
    request['Authorization'] = "Bearer #{self.get_access_token}"

    if body
      request['Content-Type'] = "application/json"
      request.body = body
    end

    response = Net::HTTP.start(url.host, url.port, :use_ssl => true, :open_timeout => DEFAULT_OPEN_TIMEOUT, :read_timeout => read_timeout) do |http|
      http.request(request)
    end

    json = JSON.parse(response.body)

    if json['error']
      Rails.logger.error("AzureAPIM #{method::METHOD} #{endpoint} failed: #{response.body}")

      # Azure reports which field was wrong in error.details - without it
      # the top level message is just "One or more fields contain incorrect values:"
      details = (json['error']['details'] || [])
        .map { |d| [d['target'], d['message']].compact.join(": ") }
        .reject { |d| d.empty? }
        .join("; ")

      message = json['error']['message'] || 'Unknown AzureAPIM error'
      message = "#{message} (#{details})" unless details.empty?

      raise AzureAPIMError.new message, json['error']['code']
    end

    json
  end

  def list_products
    request(Net::HTTP::Get, "products")
  end

  # nil if there's no such user
  def find_user(user:)
    request(Net::HTTP::Get, "users/#{user}")
  rescue AzureAPIMError => e
    raise if e.code != "ResourceNotFound"
  end

  # nil if there's no such user. Azure allows only one user per email address.
  def find_user_by_email(email:)
    quoted = email.gsub("'", "''")

    request(Net::HTTP::Get, "users", params: { "$filter": "email eq '#{quoted}'" })
      .find { |user| user.dig("properties", "email").to_s.casecmp?(email) }
  end

  def list_subscriptions_for_user(user:)
    request(Net::HTTP::Get, "users/#{user}/subscriptions")
  end

  def create_or_update_user(user:, email:, first_name:, last_name:)
    body = {
      "properties": {
        "email": email,
        "firstName": first_name,
        "lastName": last_name
      }
    }

    request(Net::HTTP::Put, "users/#{user}", body: JSON.generate(body))
  end

  def create_subscription_to_product(user:, product:, email:)
    sid = "#{product}-#{user}"

    body = {
      "properties": {
        # Azure APIM rejects display names over 100 characters. Product names
        # plus a group's placeholder email can exceed that, so truncate.
        "displayName": "#{product} #{email}".truncate(100),
        "scope": "/products/#{product}",
        "ownerId": "/users/#{user}",
        # Products that require approval (the paid ones) create their
        # subscriptions in the "submitted" state, which cannot call the
        # product's APIs. The admin clicking "Sign up" is the approval,
        # so create the subscription already active.
        "state": "active"
      }
    }

    request(Net::HTTP::Put, "subscriptions/#{sid}", body: JSON.generate(body))

    sid
  end

  def show_api_keys(sid:)
    request(Net::HTTP::Post, "subscriptions/#{sid}/listSecrets")
  end

  # Usage totals per subscription from start_time until now. There's a row for every
  # subscription in the service, so this can span several pages.
  # https://learn.microsoft.com/en-us/rest/api/apimanagement/reports/list-by-subscription?view=rest-apimanagement-2022-08-01&tabs=HTTP
  #
  # Aggregating a whole usage year is slow, so this gets a much longer
  # timeout than the other calls.
  def usage_by_subscription_since(start_time:)
    request(Net::HTTP::Get, "reports/bySubscription", follow_pages: true, read_timeout: USAGE_READ_TIMEOUT, params: {
      "$filter": "timestamp ge datetime'#{start_time.utc.strftime("%Y-%m-%dT%H:%M:%S")}'"
    })
  end
end