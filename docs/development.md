# Development

## Setting up

1. Get Discourse running with [its Docker guide](https://meta.discourse.org/t/install-discourse-for-development-using-docker/102009), but before you start the container, link this plugin into your copy of Discourse:

   ```bash
   ln -s /path/to/discourse-apim plugins/discourse-apim
   ```

   If the container already exists, recreate it with `d/shutdown_dev; d/boot_dev`. That's when it picks up new links.

2. Install the [Azure CLI](https://learn.microsoft.com/en-us/cli/azure/install-azure-cli-linux) in the container, and sign in. The plugin uses this when it's not on an Azure machine and there's no client secret in its settings.

   ```bash
   d/shell
   curl -sL https://aka.ms/InstallAzureCLIDeb | sudo bash
   az login --use-device-code
   ```

3. Fill in the plugin's settings, then press **Fetch from Azure** on the API dashboard at `/apim`. It then updates every 10 minutes while Discourse is running.

You don't need Azure to run the tests.

> [!WARNING]
> Getting, giving, replacing, suspending or moving a key changes the real service your settings point at. Inviting, messaging or asking customers emails real people. Looking around is safe, but for anything that writes, use [a test service](test-apim-runbook.md).

## Checking your changes

```bash
s/test       # Ruby and browser tests, about four minutes
s/test-js    # JavaScript unit tests
s/lint       # Discourse's own linters, or s/lint --fix
```

They run in Discourse's container, so it needs to be up. None of them contact Azure: `spec/support/fake_azure.rb` stands in for it. If you add a call to Azure, add it there too.

GitHub runs these too, on every pull request, on every push to `live` and once a week, using [Discourse's own checks for plugins](https://github.com/discourse/.github). They also check the notes of each model's columns, which this updates after a migration:

```bash
d/exec bash -c 'LOAD_PLUGINS=1 bin/annotaterb models --model-dir plugins/discourse-apim/app/models'
```

Rebuilding a forum upgrades Discourse as well, and its changes can break a plugin without warning. Before you deploy, run the tests on the newest version. To run them in a different container, put its name in `DISCOURSE_DEV_CONTAINER`.

To check that what you're signed in as can read everything the plugin needs from a real service, run this from your copy of Discourse. It changes nothing:

```bash
d/rails runner plugins/discourse-apim/s/azure-smoke-test.rb
```

## Older versions of Discourse

Sites on the newest Discourse get whatever's on `live`. When a version such as 2027.1 comes out, a workflow makes a branch called `d-compat/2027.1` from what `live` had just before, and sites that stay on that version get that branch instead. If you fix something they need too, such as a security problem, [add it to those branches](https://github.com/discourse/discourse/blob/main/docs/developer-guides/docs/03-code-internals/06-version-compatibility.md) as well.

## Where things are

| Path | What's there |
| --- | --- |
| `app/services/discourse_apim/azure_apim.rb` | Every call to Azure |
| `app/services/discourse_apim/outside_request.rb` | Checks where a request is going before it's sent, for the calls above and `try_it.rb` |
| `app/services/discourse_apim/azure_user_id.rb` | Which Azure user belongs to which person or group |
| `app/services/discourse_apim/sync.rb` | Copies plans, API definitions, keys and usage into our tables, every 10 minutes |
| `app/services/discourse_apim/owners.rb` | Works out who each key belongs to |
| `app/services/discourse_apim/key/` | Invites people to have a key, gives it to them once they've joined, moves it to another plan if they ask, suspends or replaces it, asks if it's still needed, messages lots of customers at once, and works out whose key one is |
| `app/models/discourse_apim/owner_notice.rb` | Why your team suspended a key, replaced it or asked for that, for as long as its owner needs to know |
| `app/services/discourse_apim/owner_message.rb` | What the owner is told about it |
| `app/models/discourse_apim/idle_check.rb` | Whether your team has asked if a key's still needed, and what they heard |
| `app/services/discourse_apim/idle_keys.rb`, `idle_message.rb` | Which keys nobody's using, who to ask about each, and what they're asked |
| `app/models/reviewable_apim_plan_request.rb` | A request for a different plan in Discourse's review queue, and the answer that's sent |
| `app/services/discourse_apim/audit_log.rb` | What's put in the staff action log |
| `app/services/discourse_apim/health.rb`, `allowance.rb` | A key's status, and how much of its limit is left |
| `app/services/discourse_apim/alert_check.rb`, `quiet_spell.rb` | When to send an alert |
| `app/services/discourse_apim/report.rb`, `team_report.rb`, `mailer.rb` | What's in the emails |
| `app/services/discourse_apim/error_summary.rb` | Why calls went wrong |
| `app/services/discourse_apim/definition_parser.rb`, `reference.rb`, `reference_page.rb` | Turns Azure's definitions into the API reference |
| `app/services/discourse_apim/try_it.rb` | Sends a request from a reference page |
| `app/services/discourse_apim/fingerprints.rb`, `built_in_key.rb` | How keys are recognised without storing them |
| `app/services/discourse_apim/key_guard.rb` | Takes keys out of what people post |
| `app/services/discourse_apim/team_notice.rb` | What your team is told |
| `app/services/discourse_apim/customer_summary.rb` | What your team sees beside a customer's topics |
| `app/services/discourse_apim/follow_ups.rb` | Who to contact, and why |
| `app/services/discourse_apim/demand.rb`, `turned_away.rb` | Who needs more calls than they're allowed, and which plan would suit them |
| `app/services/discourse_apim/lookalikes.rb` | Keys that might be the same customer's |
| `app/services/discourse_apim/contact_list.rb`, `addressee.rb` | Which customers your team can message here, and email addresses for the rest |
| `app/services/discourse_apim/invitees.rb` | Who's been invited to have each key, and who else could be |
| `app/services/discourse_apim/email_domains.rb` | Who's on your own team, and which email domains belong to one organisation |
| `app/services/discourse_apim/customer_health.rb`, `next_steps.rb` | How every organisation is doing, and what to do next about each |
| `app/services/discourse_apim/organisations.rb`, `organisation.rb` | Which keys go together, and who to write to about them |
| `app/services/discourse_apim/api_health.rb`, `api_problem.rb` | How each API is doing, and what counts as a problem |
| `app/services/discourse_apim/usage_report.rb`, `yearly_usage.rb` | Calls by month and year, for the team and for each key |
| `app/models/discourse_apim/usage_period.rb` | Which months and years there are figures for |
| `app/services/discourse_apim/dashboard.rb`, `owner_page.rb` | What's on each page |
| `app/services/discourse_apim/customer_key.rb`, `key_details.rb` | A key as your team sees it, in every list and in the window that opens from them |
| `app/services/discourse_apim/plan/`, `api/`, `operation/`, `recipient/` | Changes to plans, the API reference and shared mailboxes |
| `app/serializers/discourse_apim/` | Turns all of that into what's sent to the pages |
| `lib/discourse_apim/guardian_extension.rb` | Who can do what |
| `lib/discourse_apim/mcp_tools.rb`, `mcp_tools/` | What people can have an AI assistant look up |
| `assets/javascripts/discourse/` | The pages, with the code samples in `lib/samples.js` |
| `app/jobs/` | What happens in the background, such as updating from Azure every 10 minutes and sending emails |
| `config/locales/` | All the wording |

[How it works](how-it-works.md) explains the rules behind them, and [roadmap.md](../roadmap.md) says what's planned.

## Things to keep to

- Never store, log or email a key, or give one to an AI assistant. Fetch it from Azure when it's needed, and recognise it by its fingerprint.
- Never show raw request addresses. They can contain personal data, such as postcodes.
- Never copy a caller's IP address from Azure's logs. If something depends on them, work it out in the query.
- Never store or log what people send from a reference page, or what comes back, as that could be personal data too. Rails logs parameters, so the page sends it as plain text instead.
- Keep calls to Azure in `app/services/discourse_apim/azure_apim.rb`, so another gateway could be supported one day.
- Work out who owns a key by exact match. Azure is picky about characters in names, but replacing the ones it doesn't like can give two people the same name, and so the same keys. New Azure users are called `discourse-user-<ID>-<random>` for that reason.
- Say what isn't known. If the logs don't go back far enough, leave a figure blank rather than showing zero.
- Put wording in the locale files, and use Discourse's own components and colours, so pages suit any theme. If something's made of several translated pieces, put them together with `Joining`, or `joinSentences` and `joinList` in `lib/apim.js`, as not every language uses the same spaces and commas.
- When you change what `definition_parser.rb` produces, raise its `VERSION`. Otherwise definitions that haven't changed in Azure aren't read again.

## Azure's APIs

The plugin uses the [Azure Resource Manager API](https://learn.microsoft.com/en-us/rest/api/apimanagement/) for everything except usage, which is a [query on the service's logs](https://learn.microsoft.com/en-us/azure/azure-monitor/logs/api/azure-resource-queries). Two older ways that you'll see in other examples have gone or are going:

- The direct management API and its shared access keys were [retired in March 2025](https://learn.microsoft.com/en-us/azure/api-management/breaking-changes/direct-management-api-retirement-march-2025).
- The reports API, which gives ready-made totals, [retires in March 2027](https://learn.microsoft.com/en-us/azure/api-management/breaking-changes/analytics-dashboard-retirement-march-2027). The plugin only uses it when it can't read the logs.

## Trying Apache APISIX

This is only for finding out how another gateway would compare. The plugin doesn't use it.

`s/apisix up -d` starts [APISIX](https://apisix.apache.org) on port 9080, with its admin API on 9180, using the settings in `apisix.conf`. To check it's working, add a route and call it:

```bash
curl -i -X PUT "http://127.0.0.1:9180/apisix/admin/routes/getting-started-ip" \
  -H "X-API-KEY: arandomapikeyfordevelopment" \
  -H "Content-Type: application/json" \
  --data-raw '{"uri": "/ip", "upstream": {"type": "roundrobin", "nodes": {"httpbin.org:80": 1}}}'

curl -i "http://127.0.0.1:9080/ip"
```

`s/apisix logs -f apisix` shows its logs, `s/apisix up -d --force-recreate` picks up changes to its settings, and `s/apisix down` stops it.
