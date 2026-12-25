# Setting up Azure

The plugin needs a way to sign in to Azure, two roles on your API Management service, and the service's request logs in a Log Analytics workspace. If it takes you a while to arrange the second role or the logs, it works without them until 15 March 2027, but [with less detail](how-it-works.md#if-it-cant-read-your-logs).

You'll need the [Azure CLI](https://learn.microsoft.com/en-us/cli/azure/install-azure-cli), and permission to give out roles, which Owners and User Access Administrators have but Contributors don't. Start with your service's ID, which the later steps use:

```bash
az login
APIM_ID=$(az apim show --name <service> --resource-group <resource group> --query id --output tsv)
```

## 1. Let your site sign in

### If it's on an Azure virtual machine

Use the machine's own identity, so there's no password to look after:

```bash
az vm identity assign --resource-group <resource group> --name <machine>

IDENTITY=$(az vm identity show --resource-group <resource group> --name <machine> \
  --query principalId --output tsv)

for role in "API Management Service Contributor" "Monitoring Reader"; do
  az role assignment create \
    --assignee-object-id "$IDENTITY" \
    --assignee-principal-type ServicePrincipal \
    --role "$role" \
    --scope "$APIM_ID"
done
```

If the machine also has user-assigned identities, leave the system-assigned one on. The plugin doesn't say which it wants, so Azure uses that one.

### If it's anywhere else

Create an app registration with a client secret:

```bash
az ad sp create-for-rbac --name discourse-apim \
  --role "API Management Service Contributor" --scopes "$APIM_ID"

az role assignment create --assignee <appId from above> \
  --role "Monitoring Reader" --scope "$APIM_ID"
```

The first command prints an `appId`, `password` and `tenant`. Put them in the plugin's client ID, client secret and tenant ID settings, with the secret last. The secret stops working after a year, so set yourself a reminder to replace it.

Our own site is on an Azure machine, so this way has had less testing. Step 3 checks that it works.

### What the roles are for

| Role | Lets the plugin |
| --- | --- |
| API Management Service Contributor | Read plans, APIs, customers and keys, create customers and keys, show, replace and suspend keys, and move keys to another plan |
| Monitoring Reader | Read the service's logs, for usage figures |

New roles usually start working within 10 minutes, but for a virtual machine's identity [it can take several hours](https://learn.microsoft.com/en-us/entra/identity/managed-identities-azure-resources/managed-identities-faq).

<details>
<summary>If you'd rather allow only what it uses</summary>

API Management Service Contributor can also change the service itself, which the plugin never does. These are the only permissions it uses, so a [custom role](https://learn.microsoft.com/en-us/azure/role-based-access-control/custom-roles) with just these should be enough. We haven't tried one.

```
Microsoft.ApiManagement/service/apis/read
Microsoft.ApiManagement/service/products/read
Microsoft.ApiManagement/service/products/apis/read
Microsoft.ApiManagement/service/products/policies/read
Microsoft.ApiManagement/service/users/read
Microsoft.ApiManagement/service/users/write
Microsoft.ApiManagement/service/users/subscriptions/read
Microsoft.ApiManagement/service/subscriptions/read
Microsoft.ApiManagement/service/subscriptions/write
Microsoft.ApiManagement/service/subscriptions/listSecrets/action
Microsoft.ApiManagement/service/subscriptions/regeneratePrimaryKey/action
Microsoft.ApiManagement/service/subscriptions/regenerateSecondaryKey/action
Microsoft.Insights/logs/read
```

If it can't read the logs, it also uses `Microsoft.ApiManagement/service/reports/read`.

</details>

## 2. Keep the service's logs

Usage figures come from the gateway's request logs. You might already collect these: look for your service's **Monitoring > Diagnostic settings** in the Azure portal. If not, add a setting there:

1. Tick **Logs related to ApiManagement Gateway**.
2. Tick **Send to Log Analytics workspace** and choose one, or [create one](https://learn.microsoft.com/en-us/azure/azure-monitor/logs/quick-create-workspace) first.
3. Choose **Resource specific** for the destination table. The plugin can't read the older kind, which puts everything in one table called `AzureDiagnostics`.

A new workspace can take up to two hours to start receiving logs.

<details>
<summary>With the Azure CLI</summary>

The portal also turns on logging for your APIs. From the command line that's a separate step, which is the last two commands here. If your service already has a `diagnostics/azuremonitor`, leave those out, as they'd replace its settings.

```bash
az monitor diagnostic-settings create \
  --name gateway-logs \
  --resource "$APIM_ID" \
  --workspace <workspace's resource ID> \
  --export-to-resource-specific true \
  --logs '[{"category": "GatewayLogs", "enabled": true}]'

APIM_URL="https://management.azure.com$APIM_ID"

az rest --method put --url "$APIM_URL/loggers/azuremonitor?api-version=2022-08-01" \
  --body '{"properties": {"loggerType": "azureMonitor", "isBuffered": true}}'

az rest --method put --url "$APIM_URL/diagnostics/azuremonitor?api-version=2022-08-01" --body "{
  \"properties\": {
    \"loggerId\": \"$APIM_ID/loggers/azuremonitor\",
    \"sampling\": {\"samplingType\": \"fixed\", \"percentage\": 100},
    \"logClientIp\": false
  }
}"
```

</details>

Some settings matter to the plugin:

- Sampling has to be 100%, or the figures will be too low. It's under **APIs > All APIs > Settings > Diagnostic Logs > Azure Monitor**, and single APIs can have their own.
- **Log client IP address**, in the same place, is only for noticing keys [whose calls come from the same places](how-it-works.md#comparing-where-calls-come-from), which is off until you choose it. Azure does the comparing, and the plugin never sees the addresses. From the command line, change `logClientIp` to `true`.
- It doesn't need request or response bodies. Leave those off, as they could contain personal data.
- 30 days of logs is enough, which is what Azure keeps unless you choose longer. The plugin copies the daily totals and keeps those for good. If you keep logs for longer, it can compare where calls come from over up to a year. Azure charges for logs by size.
- The `ApiManagementGatewayLogs` table has to be on the Analytics plan, which is the default. The plugin can't read Basic or Auxiliary tables.
- The workspace's access control mode has to be "Use resource or workspace permissions", which it will be unless it was made before March 2019.

## 3. Check it works

Fill in the plugin's settings, then run this on your server. It makes every kind of read the plugin does, says which are allowed and which permission any others need, and changes nothing:

```bash
cd /var/discourse
./launcher enter app
rails runner plugins/discourse-apim/s/azure-smoke-test.rb
```

## If something's wrong

The dashboard shows the last problem it had with Azure.

| What it says | What to do |
| --- | --- |
| This site isn't allowed to read your service's logs | Give it the Monitoring Reader role. If you just did, it can take a few hours. |
| There are no calls in your service's logs | Check the diagnostic setting, and that it uses resource-specific tables. Azure can also say this when the role is missing. |
| Could not get an Azure access token | The machine has no identity, or the client ID, secret and tenant ID are blank. |
| Azure didn't accept the tenant ID, client ID and client secret | Check all three. The secret might have expired. |
| ... does not have authorization to perform action ... | Give it the API Management Service Contributor role. If you just did, it can take a few hours. |
| Nobody has made a call for a few days | The logs might have stopped. Reports wait until there are calls again. |
| ... all resolved IPs were disallowed | Your network gives Azure a private address, which Discourse won't connect to. Add `management.azure.com` to the `allowed_internal_hosts` setting, and `api.loganalytics.azure.com` too if it says that about the logs. |

## Limits

The plugin shows people the limits on their plan. It reads these from the product's own policy in Azure:

```xml
<quota calls="250" renewal-period="2592000" />
<rate-limit calls="5" renewal-period="60" />
```

It doesn't notice limits anywhere else, such as on a single API, or ones made with `quota-by-key`, bandwidth or [named values](https://learn.microsoft.com/en-us/azure/api-management/api-management-howto-properties).

If you want people to know what's expected without blocking anyone, leave the quota out and set a guide on the dashboard instead. [How it works](how-it-works.md#limits) has more on both.
