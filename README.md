# discourse-apim

RCPCH API access management within Discourse

## Setup

- Ensure Docker is installed and running
- Check out the main Discourse GitHub repo (https://github.com/discourse/discourse)
- Check out this repository
- Create a symlink between the main Discourse repo and this repo
  - In the Discourse repo run `ln -s [location of this repo] plugins/discourse-apim`
- Follow the [Discourse Docker development instructions](https://meta.discourse.org/t/install-discourse-for-development-using-docker/102009#step-2-start-container-6)
  - `d/boot_dev --init`
  - Run the Rails backend in one terminal: `d/rails s`
  - Run the Ember frontend in another: `d/dev --only ember`
- Install the Azure CLI in the dev container so the plugin can authenticate against Azure APIM locally (there's no VM managed identity to fall back on outside of production - see below)
  - `d/exec /bin/bash` to get a shell
  - `curl -sL https://aka.ms/InstallAzureCLIDeb | sudo bash` (https://learn.microsoft.com/en-us/cli/azure/install-azure-cli-linux?pivots=apt)
- Log in so the container can access the Azure APIs: `az login --use-device-code` and follow the instructions

## APISIX (Local Development)

- Start APISIX + etcd:
  - `s/apisix up -d`
- The APISIX config is mounted from `apisix.conf` to `/usr/local/apisix/conf/config.yaml` in the container.
- Create a test route:

```bash
curl -i -X PUT \
  "http://127.0.0.1:9180/apisix/admin/routes/getting-started-ip" \
  -H "X-API-KEY: arandomapikeyfordevelopment" \
  -H "Content-Type: application/json" \
  --data-raw '{
    "uri": "/ip",
    "upstream": {
      "type": "roundrobin",
      "nodes": {
        "httpbin.org:80": 1
      }
    }
  }'
```

- Verify proxying:
  - `curl -i "http://127.0.0.1:9080/ip"`
- Useful commands:
  - `s/apisix logs -f apisix`
  - `s/apisix up -d --force-recreate` (reload after config changes)
  - `s/apisix down`

## Testing against Azure

Development points at whichever APIM instance the site settings name, so pointing it at production means a stray click on "Sign up" creates a real user and subscription. [docs/test-apim-runbook.md](docs/test-apim-runbook.md) walks through standing up a disposable APIM instance with a mock Digital Growth Charts API and its own RBAC, and covers verifying that a role assignment is actually sufficient.

## Checking Azure connectivity and permissions

`s/azure-smoke-test.rb` exercises every read the plugin makes through Azure Resource Manager and reports, per call, whether the identity you're authenticating as is allowed to make it. It creates and changes nothing, so it can't check sign up. Run it from the Discourse root with the plugin's site settings configured:

```bash
d/exec bundle exec rails runner plugins/discourse-apim/s/azure-smoke-test.rb
```

Locally this authenticates as your own `az login`, which confirms the ARM calls work but tells you nothing about the production VM's managed identity. Run it *on the production VM* to check the managed identity itself.

Note that `listSecrets` - which the plugin needs in order to show anyone an API key - is not included in Reader or most other built-in roles. To check the role assignment from the Azure side without deploying anything:

```bash
# The principal ID of the VM's managed identity
az vm identity show --resource-group <rg> --name <vm> --query principalId -o tsv

# What that identity can do to the APIM service
az role assignment list --assignee <principalId> --include-inherited --include-groups \
  --scope /subscriptions/<subId>/resourceGroups/<rg>/providers/Microsoft.ApiManagement/service/<serviceName> \
  -o table
```

## Monthly usage emails

Until the plugin sends them itself (R40 in the [roadmap](roadmap.md)), `s/monthly-usage-email.py` emails API key owners a summary of last month's usage. It runs from cron and does not need Discourse. See [docs/monthly-usage-email.md](docs/monthly-usage-email.md).

## Running the tests

```bash
s/test
```

This needs the Discourse dev container to be running. The tests make no calls to Azure.

## Implemented

- Self service generate API credentials for individuals (ie our free tiers)
- Admins can generate API credentials for groups (ie paying customers)
- Show existing API credentials to individuals and members of customer groups
- Show usage for the current subscription year on request (resets on the anniversary of the subscription being created, not 1st January)

## Roadmap

See [roadmap.md](roadmap.md).

## Data Model

Each row in the plugin UI is a combination of three Azure APIM concepts:

- [User](https://learn.microsoft.com/en-us/azure/api-management/api-management-howto-create-or-invite-developers)
  - One to one mapping with a user in our Discourse forum
  - For Discourse groups (ie paying customers) we create a single user representing the group
- [Product](https://learn.microsoft.com/en-us/azure/api-management/api-management-howto-add-products?tabs=azure-portal)
  - One to one mapping with an API
  - Free products do not require approval and must have quota or rate limiting
  - Paid for products require approval and are only shown to users within a customer group in Discourse
- [Subscription](https://learn.microsoft.com/en-us/azure/api-management/api-management-subscriptions)
  - Essentially the API key, the mechanism for a user to consume a product
  - Each user (including customer group ones) should have only one subscription per product
  - They may however have older ones that are no longer active or come from an old APIM instance

From now on if we refer to "User" below it can be both users that represent individuals on the free tier and a user representing a group.

The Discourse plugin talks to Azure APIM through the [Azure Resource Manager REST API](https://learn.microsoft.com/en-us/rest/api/apimanagement/apimanagementrest/api-management-rest) (the older direct APIM management API, and the shared access signature keys it used, were [retired in March 2025](https://learn.microsoft.com/en-us/azure/api-management/breaking-changes/direct-management-api-retirement-march-2025)). We authenticate with an access token for the production VM's [managed identity](https://learn.microsoft.com/en-us/entra/identity/managed-identities-azure-resources/how-to-use-vm-token), which needs an RBAC role assignment (eg. API Management Service Contributor) on the resource group. Locally there's no managed identity to use, so the plugin falls back to `az account get-access-token` - hence the Azure CLI setup step above.

To generate the list of APIs we combine the following API calls:

- [Product - List By Service](https://learn.microsoft.com/en-us/rest/api/apimanagement/product/list-by-service?view=rest-apimanagement-2022-08-01&tabs=HTTP).
  - For individual users we filter by products that do not require approval so they can only sign up to our free products.
  - For a paid customer group we show the products they have been signed up for
  - For administrators viewing either we show all products regardless, allowing them to match as they see fit
- [User Subscription - List](https://learn.microsoft.com/en-us/rest/api/apimanagement/user-subscription/list?view=rest-apimanagement-2022-08-01&tabs=HTTP)
  - Contains a `scope` field against each subscription which we match against the products to show which ones they already have credentials for

To display API keys we can use:

- [Subscription - List Secrets](https://learn.microsoft.com/en-us/rest/api/apimanagement/subscription/list-secrets?view=rest-apimanagement-2022-08-01&tabs=HTTP)

To show usage for the current subscription year (fetched when the user asks, as it can be slow) we work out the most recent anniversary of the subscription's `createdDate` and call:

- [Reports - List By Subscription](https://learn.microsoft.com/en-us/rest/api/apimanagement/reports/list-by-subscription?view=rest-apimanagement-2022-08-01&tabs=HTTP) from that date until now

To request a new API key is two API calls:

- [User - Create Or Update](https://learn.microsoft.com/en-us/rest/api/apimanagement/user/create-or-update?view=rest-apimanagement-2022-08-01&tabs=HTTP)
  - It's fine to call that on every request as if the user already exists
    it won't fail
  - The resource name is `discourse-user-<Discourse ID>-<random>`, or
    `discourse-group-...` for a group. Never derive it from an email address or
    group name: Azure is picky about characters, and replacing them can give two
    people the same name, and so the same keys.
  - Older ones were derived that way. We only use those once Azure's record of
    the email address (or group name) matches exactly. See `services/azure_user_id.rb`.
- [Subscription - Create Or Update](https://learn.microsoft.com/en-us/rest/api/apimanagement/subscription/create-or-update?view=rest-apimanagement-2022-08-01&tabs=HTTP)

We save the user IDs as a custom field on the appropriate Discourse user or group. This allows us to manually change them to accomodate those generated by hand in the Azure UI before this plugin was built. Admins can change a group's user from its API keys page. To link an individual to an Azure user with a different email address, use the Rails console: `AzureUserId.confirm(User.find_by_username("..."), "<Azure user ID>")`.
