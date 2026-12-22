# Read-only smoke test against a real Azure APIM instance.
#
# Exercises every read the plugin makes through Azure Resource Manager, so you
# can tell whether the identity you're authenticating as has the permissions the
# plugin needs. It creates and changes nothing, so it can't check sign up.
#
# Run it from the Discourse root, with the plugin's site settings configured:
#
#   d/exec bundle exec rails runner plugins/discourse-apim/s/azure-smoke-test.rb
#
# Locally that authenticates as your own Azure CLI login (`az login`), which
# tells you the ARM calls themselves work but says nothing about the production
# VM's managed identity. On the production VM it authenticates as that managed
# identity, which is the thing you actually want to verify.

require_relative "../services/azure_apim"

def check(description, permission)
  print "#{description.ljust(32)} "
  result = yield
  count = result.is_a?(Array) ? " (#{result.length})" : ""
  puts "OK#{count}"
  result
rescue AzureAPIMError => e
  puts "FAILED [#{e.code || "no code"}]"
  puts "  #{e.message}"
  puts "  needs: #{permission}"
  @failed = true
  nil
end

apim = AzureAPIM.instance

puts "Service:        #{SiteSetting.discourse_apim_azure_service_name}"
puts "Resource group: #{SiteSetting.discourse_apim_azure_resource_group_name}"
puts "Subscription:   #{SiteSetting.discourse_apim_azure_subscription_id}"
puts

token_source =
  begin
    apim.access_token_from_managed_identity ? "VM managed identity" : "Azure CLI (az login)"
  rescue SystemCallError, SocketError, Net::OpenTimeout, Net::ReadTimeout
    "Azure CLI (az login)"
  end
puts "Authenticating via: #{token_source}"
puts

check("List products", "service/products/read") { apim.list_products }

usage =
  check("Read usage reports", "service/reports/read") do
    apim.usage_by_subscription_since(start_time: 30.days.ago)
  end

# The plugin never lists every user or key, so borrow one from the usage report
row = usage&.find { |r| r["userId"].present? && r["subscriptionId"].present? }

if row
  check("List a user's subscriptions", "service/users/subscriptions/read") do
    apim.list_subscriptions_for_user(user: row["userId"].split("/").last)
  end

  # The sharp one: Reader and most built-in roles do NOT include listSecrets, but
  # the plugin can't show anybody an API key without it.
  check("Show an API key", "service/subscriptions/listSecrets/action") do
    apim.show_api_keys(sid: row["subscriptionId"].split("/").last)
  end
else
  puts "List a user's subscriptions      SKIPPED (no keys in the usage report)"
  puts "Show an API key                  SKIPPED (no keys in the usage report)"
end

exit 1 if @failed
