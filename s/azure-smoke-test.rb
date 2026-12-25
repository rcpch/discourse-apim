# Read-only smoke test against a real Azure API Management service.
#
# Exercises every read the plugin makes, so you can tell whether the identity it signs in
# with has the permissions it needs. It creates and changes nothing, so it can't check
# signing up or replacing keys.
#
# Run it from the Discourse root, with the plugin's site settings filled in:
#
#   bundle exec rails runner plugins/discourse-apim/s/azure-smoke-test.rb
#
# It signs in the same way the plugin does. On your own machine that's usually your Azure
# CLI login (`az login`), which says nothing about what the forum's own identity can do, so
# run it on the server too.

require_relative "../services/azure_apim"

def check(description, permission)
  print "#{description.ljust(32)} "
  result = yield
  puts result.is_a?(Array) ? "OK (#{result.length})" : "OK"
  result
rescue AzureAPIMError => e
  puts "FAILED [#{e.code || "no code"}]"
  puts "  #{e.message}"
  puts "  needs: #{permission}"
  @failed = true
  nil
end

def signed_in_with(apim)
  if SiteSetting.discourse_apim_azure_client_secret.present?
    return "app registration (client secret)"
  end

  apim.access_token_from_managed_identity ? "managed identity" : "Azure CLI (az login)"
rescue *DiscourseApim::OutsideRequest::ERRORS
  "Azure CLI (az login)"
end

abort "Fill in the plugin's Azure settings first." if !DiscourseApim.configured?

apim = AzureAPIM.instance

puts "Service:        #{SiteSetting.discourse_apim_azure_service_name}"
puts "Resource group: #{SiteSetting.discourse_apim_azure_resource_group_name}"
puts "Subscription:   #{SiteSetting.discourse_apim_azure_subscription_id}"
puts "Signing in as:  #{signed_in_with(apim)}"
puts

service = "Microsoft.ApiManagement/service"
products = check("List plans", "#{service}/products/read") { apim.list_products }

if (product = products&.first)
  check("Read a plan's limits", "#{service}/products/policies/read") do
    apim.product_policy(product: product["name"])
  end
  check("List a plan's APIs", "#{service}/products/apis/read") do
    apim.list_apis_for_product(product: product["name"])
  end
end

apis = check("List APIs", "#{service}/apis/read") { apim.list_apis }

# Azure can only make definitions for REST APIs
if (api = apis&.find { |a| (a["properties"]["type"] || "http") == "http" })
  check("Read an API's definition", "#{service}/apis/read") do
    apim.api_definition(api: api["name"])
  end
end

check("List customers", "#{service}/users/read") { apim.list_users }
keys = check("List keys", "#{service}/subscriptions/read") { apim.list_subscriptions }

# Never the built-in key, which opens every API
key =
  keys&.find do |k|
    k["name"] != DiscourseApim::BuiltInKey::AZURE_ID && k.dig("properties", "ownerId").present?
  end

if key
  check("List one customer's keys", "#{service}/users/subscriptions/read") do
    apim.list_subscriptions_for_user(user: key.dig("properties", "ownerId").split("/").last)
  end

  # The sharp one: Reader and most built-in roles do NOT include listSecrets, but the
  # plugin can't show anybody their key without it.
  check("Show a key (not printed)", "#{service}/subscriptions/listSecrets/action") do
    apim.show_api_keys(sid: key["name"])
  end
elsif keys
  puts "List one customer's keys         SKIPPED (no customers have keys yet)"
  puts "Show a key (not printed)         SKIPPED (no customers have keys yet)"
end

logs = "Microsoft.Insights/logs/read, such as through the Monitoring Reader role"
since = check("Find where the logs start", logs) { apim.first_logged_call }

if since
  puts "  #{since.utc.to_date}"
  check("Read the last day's usage", logs) do
    apim.usage(from: 1.day.ago, to: Time.now, hourly: true)
  end
  check("Read why calls went wrong", logs) { apim.call_errors(from: 1.day.ago, to: Time.now) }
  check("Read which endpoints were used", logs) do
    apim.endpoint_calls(from: 1.day.ago, to: Time.now)
  end
  check("Read how each API is doing", logs) { apim.api_usage(from: 1.day.ago, to: Time.now) }
  if SiteSetting.discourse_apim_compare_callers
    check("Compare where calls come from", logs) { apim.matching_keys(from: 1.year.ago) }
  end
else
  # It can manage with these until Microsoft turns them off, on 15 March 2027
  check("Read Azure's reports instead", "#{service}/reports/read") do
    apim.reported_usage(from: 1.day.ago, to: Time.now)
  end
  check("Read how each API is doing", "#{service}/reports/read") do
    apim.reported_api_usage(from: 1.day.ago, to: Time.now)
  end
end

exit 1 if @failed
