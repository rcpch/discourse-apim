# discourse-apim

A developer portal for [Azure API Management](https://azure.microsoft.com/products/api-management), inside your [Discourse](https://www.discourse.org) forum.

People who use your APIs get their keys, see their usage and hear about problems in the same place they come for help. Your team gets one page with every customer on it, which is hard to get from Azure.

![The API dashboard. Customers who need attention come first, each with the reason, then a chart of calls by day, then every customer with their status, calls, limit and last call.](docs/images/dashboard.png)

*The dashboard, with made-up customers.*

## What it does

**For people using your APIs**, on their own page and their groups' pages:

- Get a key for any plan you've opened to everyone.
- See whether each key is working, when it was last used and how much of its limit is left.
- See calls by day for the last month, three months or year, and download them.
- Replace a key without downtime. Every Azure key comes with a spare, and the page takes you through switching to it.
- Share keys with a team. Everyone in a Discourse group sees its keys, so nothing depends on one person.
- Choose weekly, monthly or no reports by email, or one every morning during a launch. Groups can add a shared mailbox.
- Get an alert when a key goes unusually quiet, most of its calls are being rejected, or it's close to its limit.

**For your team**, on a dashboard you can open to any group:

- See who needs attention, and why.
- Search, sort, filter and download every customer, with their plan, usage, trend and last call.
- Choose which person or group each key belongs to, including keys made in Azure before you installed this.
- Set guide limits, for plans where you want people to know what's expected but never want to cut them off.

![A group's API keys page, showing one key that's working normally, how much of its guide limit has been used, and a chart of its calls by day.](docs/images/keys.png)

## What you need

- Discourse 2026.11 or later, hosted somewhere you can install plugins.
- Azure API Management, on any tier except Consumption, which has no users or request logs.
- The service's request logs in a Log Analytics workspace. Without them people can still get keys, but there are no usage figures, reports or alerts.

## Quick start

1. Add the plugin to the `hooks` section of your `app.yml`, then [rebuild your site](https://meta.discourse.org/t/19157):

   ```yaml
   hooks:
     after_code:
       - exec:
           cd: $home/plugins
           cmd:
             - git clone https://github.com/discourse/docker_manager.git
             - git clone https://github.com/rcpch/discourse-apim.git
   ```

2. In Azure, let your site manage the service and read its logs. [Setting up Azure](docs/azure-setup.md) has the commands.
3. In your site's settings, at `/admin/plugins/discourse-apim/settings`, fill in the service name, subscription ID and resource group.
4. Open **API dashboard** in the sidebar. The first update takes about a minute, or longer if your logs go back a long way.
5. Give keys without an owner to the right people or groups, and set any guide limits.
6. When you're happy with what you see, turn on reports and alerts. Nobody gets an email until you do.

## Settings

| Setting | What it's for | Default |
| --- | --- | --- |
| `discourse_apim_enabled` | Turns the plugin on. Nothing appears until the next three are filled in. | On |
| `discourse_apim_azure_service_name` | Your service's name, as in `https://NAME.azure-api.net` | |
| `discourse_apim_azure_subscription_id` | The Azure subscription it's in | |
| `discourse_apim_azure_resource_group_name` | The resource group it's in | |
| `discourse_apim_azure_tenant_id`, `_client_id` and `_client_secret` | How to sign in to Azure, if your site isn't hosted there | |
| `discourse_apim_gateway_url` | Where people call your APIs, if you use your own domain | Azure's address |
| `discourse_apim_dashboard_groups` | Groups that can see the dashboard. Admins always can. | Admins |
| `discourse_apim_confirm_before_showing_keys` | Ask people to confirm it's them before showing a key | On |
| `discourse_apim_reports_enabled` | Send usage reports | Off |
| `discourse_apim_alerts_enabled` | Send alerts | Off |
| `discourse_apim_default_report_frequency` | How often people get reports until they choose | Monthly |
| `discourse_apim_timezone` | Timezone for reports, such as `Europe/London` | UTC |

## Good to know

- Keys aren't stored in Discourse, or put in emails or logs. They're fetched from Azure when someone asks to see one. Creating, showing, replacing and reassigning keys is recorded in the staff action log.
- The dashboard never shows keys. Admins can see a group's key on the group's page, but never a person's.
- Azure decides what's blocked. If a plan has a quota in Azure, people see that limit. Guide limits set here are only ever shown.
- Figures are a few minutes old. They're updated every 10 minutes, and days are in UTC. History starts where your logs do, and is then kept even after Azure deletes the logs.
- It's in English only for now.

[How it works](docs/how-it-works.md) has the detail, including how keys are matched to people, when alerts are sent and who can do what.

## Documentation

- [Setting up Azure](docs/azure-setup.md)
- [How it works](docs/how-it-works.md)
- [Development](docs/development.md)
- [A test service in Azure](docs/test-apim-runbook.md)
- [Monthly usage emails without the plugin](docs/monthly-usage-email.md)
- [Roadmap](roadmap.md)

## Licence

[MIT](LICENSE). Made by the [Royal College of Paediatrics and Child Health](https://www.rcpch.ac.uk), for the people using its [Digital Growth Charts API](https://growth.rcpch.ac.uk).
