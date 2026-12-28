# A test service in Azure

Getting, giving, replacing and moving keys changes whichever service the plugin's settings point at. This sets up a separate one, with a pretend API, so you can try those without touching your customers. It all goes in one resource group, so you can delete it with one command.

## What it costs

The cheapest tier that works is Developer, at about 48 USD a month. It's billed by the hour, so a day costs about 1.60 USD. Check [the current price](https://azure.microsoft.com/pricing/details/api-management/) first.

The Consumption tier is free to begin with but [doesn't have](https://learn.microsoft.com/en-us/azure/api-management/api-management-features) users or request logs, and the plugin needs both.

A new service takes 30 to 45 minutes to create, so decide whether to keep it or make one each time.

## Before you start

You need the [Azure CLI](https://learn.microsoft.com/en-us/cli/azure/install-azure-cli), and permission to create resource groups and give out roles. Owners have both, but Contributors can't give out roles.

```bash
az login
az account set --subscription <subscription ID>

RG=discourse-apim-test
LOCATION=uksouth
APIM_NAME=<something unique across all of Azure>
```

## 1. Create the service

```bash
az group create --name "$RG" --location "$LOCATION"

az apim create --name "$APIM_NAME" --resource-group "$RG" --location "$LOCATION" \
  --sku-name Developer \
  --publisher-name "Test" \
  --publisher-email "$(az account show --query user.name --output tsv)" \
  --no-wait
```

Wait until this says `Succeeded`:

```bash
az apim show --name "$APIM_NAME" --resource-group "$RG" --query provisioningState --output tsv
```

Then keep its ID, which everything below uses:

```bash
APIM_ID=$(az apim show --name "$APIM_NAME" --resource-group "$RG" --query id --output tsv)
APIM_URL="https://management.azure.com$APIM_ID"
AV="api-version=2022-08-01"
```

## 2. Send its logs somewhere

```bash
az monitor log-analytics workspace create --resource-group "$RG" --workspace-name "$APIM_NAME-logs"
```

Then follow [Keep the service's logs](azure-setup.md#2-keep-the-services-logs), choosing this workspace. Its ID, for the command line, is:

```bash
az monitor log-analytics workspace show --resource-group "$RG" --workspace-name "$APIM_NAME-logs" \
  --query id --output tsv
```

## 3. Add a pretend API

Azure can answer calls itself with an example response, so there's nothing else to run. The CLI has no commands for some of this, so it uses `az rest`.

```bash
az rest --method put --url "$APIM_URL/apis/example?$AV" --body '{
  "properties": {
    "displayName": "Example API",
    "path": "example",
    "protocols": ["https"],
    "subscriptionRequired": true,
    "serviceUrl": "https://example.invalid"
  }
}'

az rest --method put --url "$APIM_URL/apis/example/operations/hello?$AV" --body '{
  "properties": {
    "displayName": "Say hello",
    "method": "GET",
    "urlTemplate": "/hello",
    "responses": [{
      "statusCode": 200,
      "representations": [{
        "contentType": "application/json",
        "examples": {"default": {"value": {"message": "hello"}}}
      }]
    }]
  }
}'

az rest --method put --url "$APIM_URL/apis/example/operations/hello/policies/policy?$AV" --body '{
  "properties": {
    "format": "xml",
    "value": "<policies><inbound><base /><mock-response status-code=\"200\" content-type=\"application/json\" /></inbound><backend><base /></backend><outbound><base /></outbound><on-error><base /></on-error></policies>"
  }
}'
```

## 4. Add some plans

One that people can join by themselves, with a limit low enough to reach, and one that only admins can give out:

```bash
az rest --method put --url "$APIM_URL/products/free?$AV" --body '{
  "properties": {
    "displayName": "Free",
    "description": "For trying things out",
    "subscriptionRequired": true,
    "approvalRequired": false,
    "state": "published"
  }
}'

az rest --method put --url "$APIM_URL/products/free/policies/policy?$AV" --body '{
  "properties": {
    "format": "xml",
    "value": "<policies><inbound><base /><quota calls=\"20\" renewal-period=\"2592000\" /></inbound><backend><base /></backend><outbound><base /></outbound><on-error><base /></on-error></policies>"
  }
}'

az rest --method put --url "$APIM_URL/products/standard?$AV" --body '{
  "properties": {
    "displayName": "Standard",
    "description": "For live systems",
    "subscriptionRequired": true,
    "approvalRequired": true,
    "state": "published"
  }
}'

for plan in free standard; do
  az rest --method put --url "$APIM_URL/products/$plan/apis/example?$AV" --body '{}'
done
```

A new service also comes with two plans of its own, Starter and Unlimited. You can hide those on the dashboard.

## 5. Let the plugin sign in

Don't test as yourself. If you're an Owner every call will work, which says nothing about whether the roles are enough. Create an app registration with only the roles the plugin asks for:

```bash
az ad sp create-for-rbac --name discourse-apim-test \
  --role "API Management Service Contributor" --scopes "$APIM_ID"

az role assignment create --assignee <appId from above> \
  --role "Monitoring Reader" --scope "$APIM_ID"
```

In the plugin's settings, fill in the service name, subscription ID and resource group, then use the `appId`, `password` and `tenant` from the first command as the client ID, client secret and tenant ID. The plugin uses those rather than your own `az login`.

## 6. Try it

1. Run the read-only check. **Find where the logs start** fails until the first calls have been logged:

   ```bash
   d/rails runner plugins/discourse-apim/s/azure-smoke-test.rb
   ```

2. On your own API keys page, at `/u/<you>/apim`, get a key for the Free plan. The page gives you a first call to make, and ticks it off when it arrives.
3. Show the key and use it a few times. After 20 calls you'll reach the limit:

   ```bash
   curl -i "https://$APIM_NAME.azure-api.net/example/hello" -H "Ocp-Apim-Subscription-Key: <key>"
   ```

4. A few minutes later, press **Refresh** on the dashboard. The first logs can take up to two hours to arrive in a new workspace.
5. On the dashboard, open the Standard plan and let customers ask to move to it. Ask for it on your own page, then approve that in Discourse's review queue. Your key should start working again straight away, as Standard has no limit.
6. Open your key on the dashboard and choose **Suspend key**. Calls with it should be rejected, and you should get a message saying why. We don't know whether Azure logs whose key those calls had, so a few minutes later see if they've been added to your key's rejected calls. Then turn it back on.
7. Choose **Replace key**, then **Replace it now**. The key you've been using should stop working, and your page should have a new one that does.
8. Try [replacing lots of keys](how-it-works.md#replacing-lots-of-keys):
   - Choose **Ask to replace** above the list, tick **Replace their spare key first** and send it.
   - On your own page, choose **Replace key**. Check that the new key works, the old one still does, and the spare you had before doesn't. You can see both keys in the Azure portal, under **Subscriptions**.
   - Turn off the old key, and check that it stops working. The dashboard should list yours under **Replaced**.
   - You can't try **Replace these keys** on a new service, as nothing has gone unused for a year.
9. In the API reference, open **Say hello** and send a request from the page. As an admin you can always do that. To let other people, turn it on there.

## 7. Delete it

```bash
az group delete --name "$RG" --yes --no-wait
az ad sp delete --id <appId>
```

Azure keeps the service's name for 48 hours. To use the name again sooner:

```bash
az apim deletedservice purge --service-name "$APIM_NAME" --location "$LOCATION"
```
