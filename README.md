# discourse-apim

[![Checks](https://github.com/rcpch/discourse-apim/actions/workflows/discourse-plugin.yml/badge.svg?branch=live)](https://github.com/rcpch/discourse-apim/actions/workflows/discourse-plugin.yml)
[![Licence: MIT](https://img.shields.io/badge/licence-MIT-blue.svg)](LICENSE)

A developer portal for [Azure API Management](https://azure.microsoft.com/products/api-management), inside your [Discourse](https://www.discourse.org) forum.

People who use your APIs get their keys, see their usage and hear about problems in the same place they come for help. Your team sees every customer on one page, with who needs help and who might need a bigger plan. That's hard to get from Azure.

![The API dashboard. Customers who need attention come first, each with the reason, then a chart of calls by day, then every customer with their status, calls, limit and last call.](docs/images/dashboard.png)

*The dashboard, with made-up customers.*

## What it does

- People get their own keys, share them with their team, and replace them without downtime.
- They see how much they've used, how close they are to their limit, and why calls were rejected. They can get that by email too.
- They read about each endpoint, and copy or send a request with their key filled in.
- Your team sees which customers need help, which might need a bigger plan, and how each API is doing.
- Your team can suspend, replace or move a key, and write to lots of customers at once.

[See everything it does](docs/features.md), with pictures.

## What you need

- Discourse 2026.11 or later, hosted somewhere you can install plugins.
- Azure API Management, on any tier except Consumption, which has no users or request logs.
- The service's request logs in a Log Analytics workspace. Until 15 March 2027 the plugin can manage without them, but [with less detail](docs/how-it-works.md#if-it-cant-read-your-logs).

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
3. In your site's settings, at `/admin/plugins/discourse-apim/settings`, fill in the service name, subscription ID and resource group, then turn on `discourse_apim_enabled`.
4. Open **API dashboard** in the sidebar. The first update takes about a minute, or longer if your logs go back a long way or it can't read them.
5. Under **Customer can't see it**, give each key to the person or group it's for, or invite people by email to have theirs. Admins can invite everyone on the list at once. Set any guide limits, and choose which plans customers can ask to move to. Under **Who to contact**, say who's paying and which keys are your own.
6. Open **API reference** in the sidebar. Save an example for any endpoint that needs a better one, and choose which endpoints people can send requests to from there.
7. In the settings, choose the group that looks after your APIs. People can then ask it for help, and its members hear about changes to keys and problems with APIs. If other people should see the dashboard or make changes on it, choose their groups too.
8. When you're happy with what you see, turn on reports and alerts. Until you do, the only emails are invitations, messages and questions that you send yourself, answers to people who've asked for a different plan, and why someone's key was suspended, replaced or turned back on.

## Settings

| Setting | What it's for | Default |
| --- | --- | --- |
| `discourse_apim_enabled` | Turns the plugin on. Nothing appears until the next three are filled in. | Off |
| `discourse_apim_azure_service_name` | Your service's name, as in `https://NAME.azure-api.net` | |
| `discourse_apim_azure_subscription_id` | The Azure subscription it's in | |
| `discourse_apim_azure_resource_group_name` | The resource group it's in | |
| `discourse_apim_azure_tenant_id`, `_client_id` and `_client_secret` | How to sign in to Azure, if your site isn't hosted there. Fill in the secret last. | |
| `discourse_apim_gateway_url` | Where people call your APIs, if you use your own domain. It has to start with `https://`. | Azure's address |
| `discourse_apim_dashboard_groups` | Groups that can see the dashboard. Admins always can. | Admins |
| `discourse_apim_manager_groups` | Groups that can also make changes on it, such as who owns each key and who's paying, and suspend or replace keys | Admins |
| `discourse_apim_team_group` | The group that looks after your APIs. People can ask it for help. | None |
| `discourse_apim_team_notices` | Tell that group about changes to keys, and problems with APIs | On |
| `discourse_apim_reference_groups` | Groups that can read the API reference | Everyone with an account |
| `discourse_apim_questions_category` | Category to suggest for questions about an endpoint | None |
| `discourse_apim_ask_purpose` | Ask people what a key is for before they get one | On |
| `discourse_apim_show_api_problems` | Tell people on their API keys page when an API they use is slow or failing | On |
| `discourse_apim_confirm_before_showing_keys` | Ask people to confirm it's them before showing a key | On |
| `discourse_apim_remove_posted_keys` | Take keys out of posts, messages and chat | On |
| `discourse_apim_compare_callers` | Look for customers with several keys by comparing where their calls come from | Off |
| `discourse_apim_shared_email_domains` | Email domains that people from different organisations use | Gmail, Outlook and others like them |
| `discourse_apim_reports_enabled` | Send usage reports, and your team's summary | Off |
| `discourse_apim_alerts_enabled` | Send alerts | Off |
| `discourse_apim_default_report_frequency` | How often people get reports until they choose | Monthly |
| `discourse_apim_timezone` | Timezone for reports, such as `Europe/London` | UTC |
| `discourse_apim_year_start_month` | Month that years start in, for usage by month and year | January, or April if your site is in British English |

## Good to know

- Keys aren't stored in Discourse, or put in emails or logs. They're fetched from Azure each time they're needed. Creating, showing, replacing, suspending, moving and reassigning keys is recorded in the staff action log.
- The dashboard never shows keys. Admins can see a group's key on the group's page, but never a person's.
- Azure decides what's blocked. If a plan has a quota in Azure, people see that limit. Guide limits set here are only ever shown.
- IP addresses never reach Discourse. If you choose to use them to notice one customer with several keys, Azure compares the addresses in its own logs and says which keys match.
- AI assistants can't look anything up here until you [let them](docs/how-it-works.md#asking-an-ai-assistant), and they never get a key.
- Figures are a few minutes old. They're updated every 10 minutes, and days are in UTC. History starts where your logs do, and is then kept even after Azure deletes the logs.
- It's in English only for now.

[How it works](docs/how-it-works.md) has the detail, including how keys are matched to people, when alerts are sent and who can do what.

## Documentation

- [What it does](docs/features.md)
- [Setting up Azure](docs/azure-setup.md)
- [How it works](docs/how-it-works.md)
- [Development](docs/development.md)
- [A test service in Azure](docs/test-apim-runbook.md)
- [Monthly usage emails without the plugin](docs/monthly-usage-email.md)
- [Roadmap](roadmap.md)

## Contributing

[Open an issue](https://github.com/rcpch/discourse-apim/issues) before you start on anything big. [Development](docs/development.md) has how to set up and test the plugin, and RCPCH's [contributing guide](https://github.com/rcpch/.github/blob/main/CONTRIBUTING.md) covers the rest.

If you've found a security problem, [report it privately](SECURITY.md). [Patient safety](SAFETY.md) has what to check before you use this with clinical systems.

## Licence

[MIT](LICENSE). Made by the [Royal College of Paediatrics and Child Health](https://www.rcpch.ac.uk), for the people using its [Digital Growth Charts API](https://growth.rcpch.ac.uk).
