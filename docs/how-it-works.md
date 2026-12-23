# How it works

Every 10 minutes the plugin copies your keys and usage figures from Azure into Discourse's database, and every hour your plans and API definitions. Pages, reports and alerts all read that copy, so they're quick and keep working if Azure doesn't.

- [Azure's names for things](#azures-names-for-things)
- [Whose key is it?](#whose-key-is-it)
- [Who can do what](#who-can-do-what)
- [Usage figures](#usage-figures)
- [Why calls went wrong](#why-calls-went-wrong)
- [Limits](#limits)
- [Statuses](#statuses)
- [Alerts](#alerts)
- [Reports](#reports)
- [Replacing a key](#replacing-a-key)
- [Keys people post](#keys-people-post)
- [API reference](#api-reference)
- [Asking your team for help](#asking-your-team-for-help)
- [What your team is told](#what-your-team-is-told)
- [What's stored, and what isn't](#whats-stored-and-what-isnt)

## Azure's names for things

| In Discourse | In Azure |
| --- | --- |
| Plan | [Product](https://learn.microsoft.com/en-us/azure/api-management/api-management-howto-add-products): a set of APIs, sometimes with a limit |
| Key | [Subscription](https://learn.microsoft.com/en-us/azure/api-management/api-management-subscriptions): it has a primary and a secondary key. We show one and keep the other as a spare |
| Customer | [User](https://learn.microsoft.com/en-us/azure/api-management/api-management-howto-create-or-invite-developers): the plugin makes one for each person or group it gives a key to |
| Limit | [Quota policy](https://learn.microsoft.com/en-us/azure/api-management/quota-policy) on the product |
| Guide limit | Nothing. It only exists in Discourse |

Azure also has groups, but the plugin doesn't use them.

## Whose key is it?

Each key belongs to one person or one Discourse group. The first of these that applies decides which:

1. An admin's choice on the dashboard.
2. An Azure user already known to be theirs, because the plugin made it for them or matched it before.
3. An Azure user with exactly the same email address as the main one on a Discourse account, which Discourse has checked.

This runs with every update, so if a customer with a key joins your forum later, it appears on their page within 10 minutes.

People keep their keys when they change their email address. Someone new who takes over an old address doesn't get them.

Keys that match nobody are listed on the dashboard under **No owner**, for an admin to assign. Until then nobody but your team can see them, and nobody gets reports or alerts about them.

Azure's built-in all-access key is left out, because it opens every API.

### Getting a key

People can get one key on each plan that's published in Azure and doesn't need approval there. Admins can give a group a key on any published plan. To stop offering a plan, hide it on the dashboard. Existing keys carry on.

Each plan is shown with its limits, its APIs, and its description from Azure, which can be in Markdown or HTML. Check that they read well before you open the page to customers.

If someone's key has been suspended in Azure, they can't get round it by asking for another on the same plan.

## Who can do what

| | People, with their own keys | Group members | Group owners | Dashboard groups | Admins |
| --- | --- | --- | --- | --- | --- |
| See usage and status | Yes | Yes | Yes | Everyone's | Everyone's |
| See the key itself | Yes | Yes | Yes | No | Groups' only |
| Replace a key | Yes | Only if the group has no owners | Yes | No | Groups' only |
| Choose how often they get reports | Yes | Yes, each for themselves | Yes, each for themselves | - | - |
| Send reports to a shared mailbox | - | Only if the group has no owners | Yes | No | Yes |
| Choose who a key belongs to, set guides, hide plans, change the API reference | No | No | No | No | Yes |

Anyone asking to see or replace a key has to confirm it's them first, such as with their password or a passkey, if they haven't recently. You can turn that off in the settings. It doesn't apply on sites where people only log in through another service, as they have no password here.

Creating, showing, replacing and reassigning a key are recorded in the staff action log, as are changes to plans, guides and the API reference, and downloads of the customer list.

[API reference](#who-can-see-it) says who can read about each API.

## Usage figures

They come from the gateway's request logs, which record every call.

| Shown as | Response codes |
| --- | --- |
| Successful | Below 400, and calls where the caller hung up before the end, as Azure counts those as successful too |
| Rejected | Everything else. The CSV splits it into blocked (401, 403 and 429), failed (500 and over) and other (such as 400, 404 and 422) |

Calls with a missing or wrong key aren't included, as nobody can tell whose they were.

- Days start and end at midnight UTC.
- "The last 30 days" is today and the 29 days before.
- Calls normally appear within about 10 minutes, but now and then Azure takes hours to log one. Each update rereads the six hours before the last one, to catch those.
- The first update reads everything in your logs, and pages say where that starts. Figures by day are then kept for good. Figures by hour are kept for 40 days.
- If a key is deleted in Azure, its figures are deleted here.

## Why calls went wrong

Each key's page groups its rejected calls by endpoint and cause, and says what to do about each. The dashboard has the same list for all your customers together.

The cause comes from the response code. When Azure turns a call away itself, it also logs why. That's how the plugin tells a limit that's been reached from an API that said no, and a wrong address from something that wasn't found. The logs don't have what was sent or what came back, so the advice can say that a value wasn't accepted, but not which one.

Calls where the caller hung up are listed last, and don't count as rejected. They're normal for maps and searches that cancel old requests.

Causes are kept by day for 400 days. They go back as far as your logs did when the plugin first read them.

## Limits

**Limits Azure enforces** come from the quota on the plan. Azure counts successful calls from when the key was created, so a 30-day limit on a key made at 10:15 on 3 July resets at 10:15 on 2 August. The plugin works that out for each key.

**Guide limits** are for plans where you want people to know what's expected but never want to cut them off. They're set on the dashboard, for a plan or for one key, and count successful calls in each calendar month. If a plan has a quota in Azure as well, that's the one people see.

Limits that reset more than once a day, or never, are described on the page but not tracked. The figures aren't detailed enough for the first, and might not go back far enough for the second.

## Statuses

| Status | When |
| --- | --- |
| **Limit reached** | Azure is blocking calls until the limit resets |
| **Unusually quiet** | See [Alerts](#alerts) |
| **Many calls rejected** | A fifth or more of calls in the last 24 hours, and at least 20 |
| **Close to its limit** | 75% or more of a limit Azure enforces, unless it resets more than once a week |
| Above its guide | It's passed a guide limit |
| Not used lately | No calls for 90 days |
| Not used yet | No calls since it was created |
| Suspended | It's been turned off in Azure |
| No usage figures yet | The logs haven't been read |
| Working normally | None of the above |

The four in bold count as needing attention, and are listed first on the dashboard.

## Alerts

Alerts go to everyone who can use the key, by Discourse notification and email, unless they've chosen never. Shared mailboxes get the email. They're off until you turn on `discourse_apim_alerts_enabled`.

| Alert | When it's sent |
| --- | --- |
| Close to a limit | At 75% and 90% of a limit Azure enforces, once each per period. Not for limits that reset more than once a week, as getting close to those is normal for some keys |
| Limit reached | Once per period. For limits that reset more than once a week, at most once a week |
| Guide limit passed | Once a month. It says nothing will be blocked |
| Most calls rejected | At least half of calls, and at least 20, in the last six hours. That also has to be a quarter higher than the key's worst six hours in the last four weeks, as some keys always have a lot rejected |
| Gone quiet | No calls for at least five of the hours it's usually used, and half as long again as its longest gap in the last four weeks. Twelve such hours is always enough |
| Key posted | When someone else [posts the key](#keys-people-post) on your site, at most once a day |

A key is "usually used" in an hour if it had calls at the same time and day in at least three of the last four weeks. So nights, weekends and keys that are only used now and then don't set off alerts.

If over a third of keys go quiet together, or over half are having most of their calls rejected, it's more likely to be a holiday or a fault with your service than something each customer can fix. Nobody is alerted, and the dashboard tells your team instead.

Quiet alerts start once there are five weeks of figures.

These numbers came from replaying two months of calls to a real service. They're not settings yet, so if they don't suit yours, please [open an issue](https://github.com/rcpch/discourse-apim/issues).

## Reports

Reports are off until you turn on `discourse_apim_reports_enabled`. People choose how often they get them, on their API keys page or from a link in any of the emails, without logging in.

| Choice | What they get |
| --- | --- |
| Every Monday | A report on the week before, Monday to Sunday, and alerts |
| At the start of each month | A report on the month before, on the first weekday other than New Year's Day, and alerts. This is the default |
| Only when something needs attention | Alerts |
| Never | Nothing |
| Daily, for two weeks | A report every morning, for a launch or a big change. It then goes back to their usual choice |

- Reports go out from 8am in the timezone you set.
- If nothing was used in a period, one email asks whether they still need the key. They don't get another until it's used again.
- If a report can't be sent in time, such as when Azure is down, it can be up to two days late for a week and five for a month. After that it's skipped.
- If nobody at all has made a call for three days, weekly and monthly reports wait, in case the logs have stopped. The dashboard says so.
- Reports aren't sent for periods your logs only partly cover.
- People who've turned off all email from your site don't get any unless they choose to.

Groups can also add up to five shared mailboxes, such as an integration team's. Nothing is sent until someone opens the link emailed to that address and confirms.

## Replacing a key

Azure gives every subscription two keys that both work. The plugin shows one, and uses the other to replace it without downtime:

1. **Replace key** shows the spare. Both keys carry on working for as long as it takes to update every system.
2. **Turn off old key** asks Azure to change the old one, which stops working straight away. The new value becomes the next spare.

Azure doesn't record which of the two a call used, so the plugin can't tell whether anything is still using the old one. It asks people to check first.

## Keys people post

If someone pastes a working key into a post, title, private message or chat, it's replaced with `[API key removed]` before it's saved. That includes edits, posts waiting for approval, and anything sent by email or through Discourse's API. You can turn this off with `discourse_apim_remove_posted_keys`.

- Whoever wrote it gets a notification.
- Anyone else who can use the key gets an [alert](#alerts).
- [Your team](#what-your-team-is-told) is told, which matters most for keys that nobody here owns.
- The key's page says so until the key is replaced.

Your team can't send people their keys this way either. Give the key an owner on the dashboard, and they can see it on their own page.

If the key was already in a post that someone then edits, other people may have copied it, so its owner is asked to replace it. [`s/find-posted-keys.rb`](../s/README.md) lists any others from before you installed the plugin.

The plugin recognises a key by its fingerprint, made with a secret that only your site has, so it still doesn't store the key. To make them it reads every key from Azure once a day, up to 100 in each update. Azure puts each of those reads in the service's activity log. If a key is changed in Azure rather than here, it can take a day to recognise the new one.

It doesn't look in:

- pictures and attached files
- profiles and group descriptions
- drafts, which only the person writing them can see
- the original of a message sent by email, which Discourse keeps for the groups in `view_raw_email_allowed_groups` (admins and moderators, unless you change it)

It recognises every key Azure makes. If you've set one yourself in Azure, it needs at least 16 characters, and no punctuation other than `-`, `_`, `+`, `/` or `=`.

## API reference

The reference, at `/apim/reference`, comes from the definition Azure holds for each API. It's read again every hour, so it keeps up with your service by itself. Each endpoint has a page with its parameters, body and responses, a request to copy in curl, PowerShell, C#, Python or JavaScript, and the topics here that mention it. People can also download the definition to use in other tools.

Azure can only export definitions for REST APIs, so any others are listed without their endpoints.

### Who can see it

- People in the groups in `discourse_apim_reference_groups` can read about every API that's in a plan on offer, which means published in Azure and not hidden on the dashboard. That's everyone with an account, unless you change it.
- Anyone can read about an API they have a working key for.
- Dashboard groups and admins can read about all of them.

On an API's page, admins can choose to show it to everyone in those groups or only to people with a key for it, whichever plans it's in.

To let people read the reference without logging in, add `anonymous_users` to the setting, or `everyone` if your version of Discourse doesn't have that.

### Examples

Requests are filled in with the examples from the definition. Where there aren't any, the plugin makes up values from their types and says so, as your API might not accept them. Admins can save a better example on the endpoint's page, and it's kept when the definition changes.

Each API also has an endpoint to start with. It's shown first in the reference, and on the page of anyone with a key they haven't used yet, where it's ticked off when their first call arrives. It's the first endpoint that should work with its example, unless an admin chooses another.

### Sending a request from the page

Admins can allow this for one endpoint at a time. It's off to begin with, as some endpoints change things or take personal data. Admins can always send a request themselves, to check an example.

It's a real call with the person's own key, so it counts towards their limit. The page says that, and asks them never to enter details about a real person. Nothing they send or get back is stored or logged by the plugin, though Azure logs it like any other call. Each person can send up to 20 a minute.

### Discussions

Each endpoint's page lists the latest topics that mention its address, up to the first parameter. **Ask a question** starts a topic with the address already in it, so it's listed there too. `discourse_apim_questions_category` sets which category it suggests.

## Asking your team for help

Choose the group that looks after your APIs in `discourse_apim_team_group`. Each key then has an **Ask for help** button, which starts a private message to that group with the key's plan, reference, status, calls in the last 30 days and most common errors filled in, but never the key. People can change any of it before they send it.

Someone with no key, and no plan they can choose, gets **Ask for a key** instead.

People only see the button if they're allowed to message the group. On the group's page, under **Manage > Interaction**, set "Who can message this group?" to everyone, or people who are new to your site won't see it.

## What your team is told

Members of `discourse_apim_team_group` who can see the dashboard get a notification when a key is:

- created or replaced here, and who by
- created, suspended, turned back on, moved to another plan or deleted in Azure
- [posted here](#keys-people-post), and who by

Each notification opens that customer on the dashboard, if the key still exists. Nobody is told about what they did themselves, and more than five changes in Azure at once are sent as one. You can turn these off with `discourse_apim_team_notices`.

The plugin can't tell who made a change in Azure. That's in your service's **Activity log** in the Azure portal.

## What's stored, and what isn't

Discourse's database gets:

- the names, descriptions and limits of your plans and APIs, and each API's definition
- each customer's name and email address from Azure
- each key's ID, name, plan and state, and a fingerprint to [recognise it by](#keys-people-post)
- how many calls each key made by day and hour, how long they took, and the endpoint and cause of those that went wrong
- people's choices about reports, and admins' about plans, guides and examples

It never holds the keys themselves. They're fetched from Azure when they're needed, and aren't put in emails, notifications or logs. It doesn't read the addresses or contents of requests in Azure's logs, because they can contain personal data.

The only things the plugin changes in Azure are creating a user or a subscription when someone gets a key, and changing the old key when someone replaces it.
