# discourse-apim

A developer portal for [Azure API Management](https://azure.microsoft.com/products/api-management), inside your [Discourse](https://www.discourse.org) forum.

People who use your APIs get their keys, see their usage and hear about problems in the same place they come for help. Your team sees every customer on one page, with who needs help and who might need a bigger plan. That's hard to get from Azure.

![The API dashboard. Customers who need attention come first, each with the reason, then a chart of calls by day, then every customer with their status, calls, limit and last call.](docs/images/dashboard.png)

*The dashboard, with made-up customers.*

## What it does

**For people using your APIs**, on their own page and their groups' pages:

- Get a key for any plan you've opened to everyone.
- See whether each key is working, when it was last used and how much of its limit is left.
- See calls by day for the last month, three months or year, and download them.
- See calls for every month and year, to check an invoice or plan next year's budget.
- See which endpoints a key calls most, why any calls were rejected, and what to do about it.
- Ask your team for help, with the key's plan, usage and errors already filled in.
- Ask an AI assistant why calls are failing, or have it write code that calls your API.
- Replace a key without downtime. Every Azure key comes with a spare, and the page takes you through switching to it.
- Ask for a different plan. If your team agrees, the same key moves to it, so there's nothing to change in your systems.
- Share keys with a team. Everyone in a Discourse group sees its keys, so nothing depends on one person.
- Choose weekly, monthly or no reports by email, or one every morning during a launch. Groups can add a shared mailbox.
- Get an alert when a key goes unusually quiet, most of its calls are being rejected, or it's close to its limit.
- Know when it's the API that's slow or failing, instead of looking for a fault in their own system.
- Paste a key into a post by mistake without giving it away. It's taken out before the post is saved.

**In an API reference**, made from the definitions Azure already holds:

- Read about each endpoint, and copy a request in curl, PowerShell, C#, Python or JavaScript with their own key filled in.
- Send a request from the page and see the response, for the endpoints you allow.
- See what's been said here about an endpoint, and ask about it.

**For your team**, on a dashboard you can open to any group:

- See who needs attention, and why.
- See a customer's plan, usage and any problems beside their topics and on their user card, without leaving the conversation.
- See who to talk to about their plan: customers who reach their limit, go over what they've agreed to, seem to be using several free keys, or are suddenly much busier. Each comes with the figures, a plan that would suit them and a message to start from.
- See how every organisation is doing in one report: what they use your APIs for, whether they pay, a year of calls, how close they are to their limit, and what to do next. Print it or download it whenever you like.
- See how much each organisation used in any month or year, who's new and who's stopped. Download it for sending invoices.
- See how each API is doing: how many calls work, how long they take compared with usual, and every problem in the last year. Hear about it when one starts failing or slows down.
- Record who's paying, which Azure doesn't, and keep notes about each customer.
- Approve or turn down requests for a different plan in Discourse's review queue. Approving one moves the key in Azure.
- Suspend a key, or replace one that isn't safe any more. If there's no hurry, ask its owner to replace it by a date, and see who has. They're told why each time.
- Ask customers if they still need keys that nobody's using, and turn off the ones they don't, so there are fewer to leak. They can answer without an account, and turn a key back on themselves if they need it after all.
- See what each customer uses their key for, and which endpoints they call.
- See which endpoints and causes are behind rejected calls.
- Find customers by plan, API, how many calls they make or whether they pay. Then download the list, or share a link to it.
- Write to everyone on that list at once, such as about planned maintenance. Customers get a message each, so they can't see who else you've told. You get email addresses for any who haven't joined yet.
- Paste in a key to see whose it is, and whether it still works.
- Give each key to the person or group it's for, including keys made in Azure before you installed this. If they haven't joined your forum yet, invite them by email, one at a time or all together, and it's theirs when they do.
- Set guide limits, for plans where you want people to know what's expected but never want to cut them off.
- Ask an AI assistant about your customers, such as who to contact this week and why.
- Hear when a key is created, replaced, suspended or moved to another plan.
- Get a summary by email every week or month.

![The dashboard's list of who to contact. Three made-up customers are listed: one reached their limit, one is over their guide, and one has two keys on a limited plan. Each has the figures behind that, whether they're paying, and buttons to email them or add a note. For the first two it says which plan would be enough.](docs/images/contact.png)

*Who to contact, worked out from their usage.*

![The dashboard's customer health report. It starts with how many calls were made by paying customers, free ones and those nobody has recorded. Then there's a line for each made-up organisation, with what it uses the API for, who to write to, its plan, a small chart of its calls by month, how close it's come to its limit and what to do next, such as talking about a bigger plan.](docs/images/health.png)

*The customer health report, with a line for each organisation.*

![The dashboard's usage page for the year so far. It starts with the number of successful calls and organisations compared with a year earlier, and how many are new or have stopped. Below are a table of calls by month, and a list of made-up organisations with whether they pay, a small chart, their calls and how many were above their guide.](docs/images/usage.png)

*How much each organisation has used, for sending invoices.*

![A topic asking why calls come back with a 403. Above the first post, a box that only the team can see says that this person's key has reached its limit, when that resets, how many calls it's made and when the last one was.](docs/images/topic.png)

*A customer's keys, beside their question.*

![A group's API keys page. Its key is working, but above its guide limit. Below that are what it's for, how much of the guide has been used, buttons to ask for a different plan and to show or replace the key, a chart of its calls by day, the endpoints it called, the calls that were rejected with the reason for each, and a button to ask for help.](docs/images/keys.png)

*A team's API keys page.*

![An endpoint's page in the API reference. It has the endpoint's address, a request to copy in five languages, a form to send one from the page, and the response that came back.](docs/images/reference.png)

*An endpoint in the API reference, after sending a request from the page.*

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

- [Setting up Azure](docs/azure-setup.md)
- [How it works](docs/how-it-works.md)
- [Development](docs/development.md)
- [A test service in Azure](docs/test-apim-runbook.md)
- [Monthly usage emails without the plugin](docs/monthly-usage-email.md)
- [Roadmap](roadmap.md)

## Licence

[MIT](LICENSE). Made by the [Royal College of Paediatrics and Child Health](https://www.rcpch.ac.uk), for the people using its [Digital Growth Charts API](https://growth.rcpch.ac.uk).
