# How it works

Every 10 minutes the plugin copies your plans, keys and usage figures from Azure into Discourse's database. Pages, reports and alerts all read that copy, so they're quick and keep working if Azure doesn't.

- [Azure's names for things](#azures-names-for-things)
- [Whose key is it?](#whose-key-is-it)
- [Who can do what](#who-can-do-what)
- [Usage figures](#usage-figures)
- [Limits](#limits)
- [Statuses](#statuses)
- [Alerts](#alerts)
- [Reports](#reports)
- [Replacing a key](#replacing-a-key)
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

If someone's key has been suspended in Azure, they can't get round it by asking for another on the same plan.

## Who can do what

| | People, with their own keys | Group members | Group owners | Dashboard groups | Admins |
| --- | --- | --- | --- | --- | --- |
| See usage and status | Yes | Yes | Yes | Everyone's | Everyone's |
| See the key itself | Yes | Yes | Yes | No | Groups' only |
| Replace a key | Yes | Only if the group has no owners | Yes | No | Groups' only |
| Choose how often they get reports | Yes | Yes, each for themselves | Yes, each for themselves | - | - |
| Send reports to a shared mailbox | - | Only if the group has no owners | Yes | No | Yes |
| Choose who a key belongs to, set guides, hide plans | No | No | No | No | Yes |

Anyone asking to see or replace a key has to confirm it's them first, such as with their password or a passkey, if they haven't recently. You can turn that off in the settings. It doesn't apply on sites where people only log in through another service, as they have no password here.

Creating, showing, replacing and reassigning a key are recorded in the staff action log, as are changes to plans and guides, and downloads of the customer list.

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

## What's stored, and what isn't

Discourse's database gets the names, descriptions and limits of your plans and APIs, each customer's name and email address from Azure, each key's ID, name, plan and state, how many calls each key made by day and hour and how long they took, and people's choices about reports.

It never holds the keys themselves. They're fetched from Azure when someone asks to see one, and aren't put in emails, notifications or logs. Request addresses and contents aren't read either, because they can contain personal data.

The only things the plugin changes in Azure are creating a user or a subscription when someone gets a key, and changing the old key when someone replaces it.
