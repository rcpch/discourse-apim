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
- [Suspending or replacing a customer's key](#suspending-or-replacing-a-customers-key)
- [Replacing lots of keys](#replacing-lots-of-keys)
- [Keys nobody's using](#keys-nobodys-using)
- [Asking for a different plan](#asking-for-a-different-plan)
- [Keys people post](#keys-people-post)
- [API reference](#api-reference)
- [Asking your team for help](#asking-your-team-for-help)
- [Asking an AI assistant](#asking-an-ai-assistant)
- [Beside topics and on user cards](#beside-topics-and-on-user-cards)
- [What your team is told](#what-your-team-is-told)
- [Who's paying](#whos-paying)
- [Finding customers](#finding-customers)
- [Who to contact](#who-to-contact)
- [Customer health](#customer-health)
- [Usage by month and year](#usage-by-month-and-year)
- [API health](#api-health)
- [Your team's summary](#your-teams-summary)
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

1. What your team chose on the dashboard.
2. An Azure user already known to be theirs, because the plugin made it for them or matched it before.
3. An Azure user with exactly the same email address as the main one on a Discourse account, which Discourse has checked.

This runs with every update, so if a customer with a key joins your forum later, it appears on their page within 10 minutes.

People keep their keys when they change their email address. Someone new who takes over an old address doesn't get them.

Azure's built-in all-access key is left out, because it opens every API.

### Keys your customers can't see

Until a key belongs to someone outside [your team](#your-own-team), its customer can't see how much it's used, and doesn't get reports or alerts about it. The dashboard lists these under **Customer can't see it**. They have:

- no owner, because they matched nobody
- an owner on your team, who might have made the key for a customer
- a group with only your team in it.

Suspended keys and ones marked as your own are left out.

An admin or manager can open a key and choose the person or group it's for. If a group already has it, they can add people on the group's own page.

If the person hasn't joined yet, **Invite by email** sends them Discourse's own invitation, with a message that you can change first. The key becomes theirs when they first log in, and a notification takes them to it. Discourse tells whoever sent the invitation too. Admins can also [invite lots of customers at once](#inviting-lots-of-customers-at-once).

Until then the key is listed under **Invited**, and isn't matched to anyone else. If they don't join, it goes back on the first list when the invitation runs out, after the number of days in `invite_expiry_days`. If you cancel it, invite someone else or choose an owner yourself, the link in the first email stops working, unless another key is waiting for the same person.

If your site has `must_approve_users` turned on, Discourse asks your staff to approve new members even if you've invited them. They can't log in, or see their key, until somebody lets them in from the review queue. To let in everyone from an organisation you know, add its email domain to `auto_approve_email_domains`.

### Inviting lots of customers at once

Admins can invite everyone on the list together:

1. On the dashboard, choose **Customer can't see it**.
2. If you don't want to invite them all, [narrow down the list](#finding-customers), such as to customers who've made at least 50 calls in the last 30 days.
3. Choose **Invite by email** above the list.
4. Change the message if you like, and leave out anybody you don't want to invite. Nothing is sent until you choose **Send invitations**.

Each person gets one email, however many of the keys are theirs. It goes to the address your team has put under **Who to write to**, or else the one in Azure. Some keys can't be included, so open each of those to choose somebody:

- The only address we know is one of your team's, who might have made the key for the customer.
- A group has the key, and only your team is in it.
- The customer already has an account here, so you can choose them as the owner.
- Your site doesn't let people join with that kind of address.

If Discourse refuses any of the others, nobody is invited, and you're told who to leave out.

Discourse only lets admins invite lots of people at once. You can turn it off with `allow_bulk_invite`.

### Getting a key

People can get one key on each plan that's published in Azure and doesn't need approval there. Admins can give a group a key on any published plan. To stop offering a plan, hide it on the dashboard. Existing keys carry on.

Each plan is shown with its limits, its APIs, and its description from Azure, which can be in Markdown or HTML. Check that they read well before you open the page to customers.

If someone's key has been suspended, they can't get round it by asking for another on the same plan. If your team has moved it off that plan in Azure, or given it to somebody else, they can get another. The first carries on as it is.

### What it's for

Before someone gets a key of their own, they say which organisation they're from and what they'll use it for. They can change this later. Anyone who hasn't said is asked on their API keys page and in their usage reports. When an admin gives a group a key, it's up to the group to fill this in.

Your team sees the answers on the dashboard, which can also list the keys that nobody has explained. `discourse_apim_ask_purpose` turns the questions off.

## Who can do what

| | People, with their own keys | Group members | Group owners | Dashboard groups | Manager groups | Admins |
| --- | --- | --- | --- | --- | --- | --- |
| See usage and status | Yes | Yes | Yes | Everyone's | Everyone's | Everyone's |
| See the key itself | Yes | Yes | Yes | No | No | Groups' only |
| [Replace a key without downtime](#replacing-a-key), or [ask for a different plan](#asking-for-a-different-plan) | Yes | Only if the group has no owners | Yes | No | No | Groups' only |
| Say if a [key nobody's using](#keys-nobodys-using) is still needed, and turn it back on if it was turned off for that | Yes | Only if the group has no owners | Yes | No | Everyone's | Everyone's |
| Say what a key is for | Yes | Only if the group has no owners | Yes | No | Yes | Yes |
| Choose how often they get reports | Yes | Yes, each for themselves | Yes, each for themselves | - | - | - |
| Send reports to a shared mailbox | - | Only if the group has no owners | Yes | No | No | Yes |
| See [who to contact](#who-to-contact), [customer health](#customer-health), [everyone's usage by month and year](#usage-by-month-and-year) and [API health](#api-health), and keep notes | No | No | No | Yes | Yes | Yes |
| Choose who a key belongs to, say who's paying, set guides, hide plans, choose which ones customers can ask for | No | No | No | No | Yes | Yes |
| [Suspend a key, replace it straight away, or ask its owner to](#suspending-or-replacing-a-customers-key) | No | No | No | No | Yes | Yes |
| [Ask customers if they still need a key](#keys-nobodys-using), or [get lots of keys replaced at once](#replacing-lots-of-keys) | No | No | No | No | Only if they're moderators | Yes |
| Answer customers who've asked for a different plan | No | No | No | No | [Only if they're moderators](#answering-a-request) | Yes |
| [Contact lots of customers at once](#contacting-lots-of-customers-at-once) | No | No | No | By email | By email, or by message if they're moderators | Yes |
| Give a group a key, change the API reference and settings | No | No | No | No | No | Yes |

Dashboard groups are the ones in `discourse_apim_dashboard_groups`. Manager groups are in `discourse_apim_manager_groups`, and need to be in the other setting too. Managers can make themselves the owner of any key and then see it, so choose people you'd trust with your customers' keys. Anyone who can see the dashboard also sees customers' details [beside their topics](#beside-topics-and-on-user-cards).

To [invite someone to have a key](#keys-your-customers-cant-see), managers also need to be in one of the groups that Discourse lets invite people, in `invite_allowed_groups`. Only admins can [invite lots of customers at once](#inviting-lots-of-customers-at-once).

Anyone asking to see or replace a key on its own page has to confirm it's them first, such as with their password or a passkey, if they haven't recently. You can turn that off in the settings. It doesn't apply on sites where people only log in through another service, as they have no password here.

Creating, showing, replacing, suspending, moving and reassigning a key are recorded in the staff action log, as are asking for one to be replaced, asking if one is still needed and hearing that it is, inviting someone to have one and messaging lots of customers at once. So are changes to plans, guides, who's paying and the API reference, and downloads of the customer list, the customer health report and usage by month and year.

[API reference](#who-can-see-it) says who can read about each API.

### Your own team

In some places the plugin treats your team differently from your customers, such as when it looks for [keys that customers can't see](#keys-your-customers-cant-see). Your team is anyone who can see the dashboard, and anyone with an email address at the same work domain as one of them or as your site's `contact_email`.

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
- Each key's page also lists the 25 endpoints it called most, whether or not the calls worked. Those figures are kept by day for 400 days.
- If a key is deleted in Azure, its figures are deleted here.

### If it can't read your logs

Usage comes from API Management's own reports instead, until [Microsoft turns those off](https://learn.microsoft.com/en-us/azure/api-management/breaking-changes/analytics-dashboard-retirement-march-2027) on 15 March 2027. They have nearly the same calls, though they can be a few percent short. They don't say:

- which endpoints were called
- why calls were rejected. **Who to contact** still lists customers who reached their limit, by counting calls that were blocked after it had been used up.
- how many calls failed because of the API. They count requests that weren't valid (400) as failed too, so the CSV does the same, and [API health](#api-health) can only show how long calls took.
- exactly when a call was made. A key's last call is right to within a few minutes if it was recent, and otherwise to the hour or day.

The first update takes about a minute for every 100 keys, and goes back up to three years. The dashboard tells admins what's stopping the plugin reading the logs. Once it can, it reads everything in them, and their figures replace the ones from the reports.

## Why calls went wrong

Each key's page groups its rejected calls by endpoint and cause, and says what to do about each. The dashboard has the same list for all your customers together.

The cause comes from the response code. When Azure turns a call away itself, it also logs why. That's how the plugin tells a limit that's been reached from an API that said no, and a wrong address from something that wasn't found. The logs don't have what was sent or what came back, so the advice can say that a value wasn't accepted, but not which one.

Calls where the caller hung up are listed last, and don't count as rejected. They're normal for maps and searches that cancel old requests.

Causes are kept by day for 400 days. They go back as far as your logs did when the plugin first read them.

## Limits

**Limits Azure enforces** come from the quota on the plan. Azure counts successful calls from when the key was created, so a 30-day limit on a key made at 10:15 on 3 July resets at 10:15 on 2 August. The plugin works that out for each key.

**Guide limits** are for plans where you want people to know what's expected but never want to cut them off. They're set on the dashboard, for a plan or for one key, and count successful calls in each calendar month. If a plan has a quota in Azure as well, that's the one people see.

If a key is moved to another plan, only calls made since then count towards the new plan's limit or guide. We don't know whether Azure does the same for limits it enforces, so a key could reach one sooner than its page says, until the first time it resets.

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
| Suspended | It's been turned off, here or in Azure |
| No usage figures yet | None have been copied from Azure |
| Working normally | None of the above |

The four in bold count as needing attention, and are listed first on the dashboard.

## Alerts

Alerts go to everyone who can use the key, by Discourse notification and email, unless they've chosen never. Shared mailboxes get the email. They're off until you turn on `discourse_apim_alerts_enabled`.

| Alert | When it's sent |
| --- | --- |
| Close to a limit | At 75% and 90% of a limit Azure enforces, once each per period. Not for limits that reset more than once a week, as getting close to those is normal for some keys |
| Limit reached | Once per period. For limits that reset more than once a week, at most once a week |
| Guide limit passed | Once a month. It says nothing will be blocked |
| Most calls rejected | At least half of calls, and at least 20, in the last six hours. That also has to be a quarter higher than the key's worst six hours in the last four weeks, as some keys always have a lot rejected. If that's because [an API is failing](#what-customers-are-told), it says so |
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
- If nothing was used in a period, one email asks whether they still need the key, unless it's been turned off. They don't get another until it's used again.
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

## Suspending or replacing a customer's key

Admins and managers can do this to any key. Open the customer from the dashboard, then choose one of these:

| Choice | What happens |
| --- | --- |
| **Suspend key** | Azure rejects any calls made with it until you choose **Turn back on**. It's still the same key then, so they don't have to change anything in their systems |
| **Replace key**, then **Ask them to replace it** | They're asked to [replace it themselves](#replacing-a-key) by a date you choose, so nothing has to stop working |
| **Replace key**, then **Replace it now** | The old key stops working straight away, and so do their systems until they've put the new one in. It's for when the old key isn't safe |

You have to say why. Whoever has the key here gets that in a message from your site, with the group in `discourse_apim_team_group` in it too, so that they can reply. Shared mailboxes get an email instead, unless they've chosen never to hear from you. The reason is on their API keys page as well, until there's nothing left for them to do.

If nobody has the key here, or only your team does, you'll have to tell the customer yourself. You can't ask anyone to replace a key that has no owner.

Everyone you've asked is listed on the dashboard under **Asked to replace**, and each one's details say whether they've started. If the date passes and they haven't finished, they're also listed under [who to contact](#who-to-contact). Nothing happens to the key by itself, so you can give them longer, replace it or suspend it. If it turns out that it doesn't need replacing, **Withdraw request** lets them know.

**Replace it now** changes the spare too, as someone could have seen that in Azure. If the customer had already started replacing the key, it only turns off the old one, as they have the new one. When you ask them to replace it, you can have [the spare replaced first](#if-somebody-could-have-seen-the-spares).

You can also turn on a key that was suspended in Azure. One that's been cancelled there, or is waiting for approval, can only be changed in Azure.

## Replacing lots of keys

This is for when somebody could have seen many of your keys, such as after a security problem. How you do it depends on whether they're being used.

### Keys that are being used

Ask the customers to replace them, so that nothing has to stop working:

1. On the dashboard, [narrow down the list](#finding-customers) if you don't want to ask everyone.
2. Choose **Ask to replace** above the list.
3. Choose a date, say why, and leave out anybody you don't want to ask. Nothing is sent until you choose **Send messages**.

Each person or group gets one message about all of their keys. Nothing is turned off when the date passes. These are left out, and the window says how many there are:

- Keys that [customers can't see here](#keys-your-customers-cant-see). They need to join first, so invite them or contact them yourself.
- Keys that customers have already started replacing. Their new key was the spare, so if somebody could have seen that too, ask them to replace it once they've finished.
- Keys that are off, that are your own, or that you've already asked about. Once the date has gone, you can ask again.

Above the list, these show how it's going:

| Filter | Keys |
| --- | --- |
| **Asked to replace** | You've asked, and they haven't finished |
| **Started replacing** | They have the new key, but haven't turned off the old one |
| **Late replacing** | The date has gone, and they haven't finished |
| **Replaced** | They've been replaced here, with the date of the last time |
| **Customer can't see it** | There's nobody here to ask |

### If somebody could have seen the spares

[Replacing a key](#replacing-a-key) gives the customer its spare. If somebody could have seen that as well, tick **Replace their spare key first**. The spare is then changed in Azure when the customer chooses **Replace key**, just before they get it.

Some customers might be using the spare without us knowing, as Azure used to show people both and doesn't record which one a call used. Changing it would stop their systems working. So before anything changes, they're shown the last four characters of the key we think they use, and have to say that it's the right one.

### Keys nobody's used for a year

You can replace these without waiting for the customer:

1. On the dashboard, choose **Not used lately** or **Not used yet**.
2. Choose **Replace these keys** above the list.
3. Say why, and leave out any you don't want to replace.

Each key and its spare are changed in Azure, and **the old ones can't be brought back**. Anybody who can see their key here gets a message, and can use the new one. The window says how many can't, as you'd have to tell them yourself.

A key is only replaced if there have been no calls, and it hasn't been made or replaced, for a year. If your figures don't go back that far, none are. It's checked again just before each one is changed. Your own keys, ones that customers have started replacing, and ones you've asked customers about lately are left out. If your usage figures are out of date, or nobody at all has made a call for three days, you can't replace any this way.

It takes a while if there are lots. If Azure stops answering, the plugin tries the rest again later. Your team is told how many were replaced.

## Keys nobody's using

A key that's been forgotten about still works, so if it leaked, nobody would notice someone else using it. You can ask customers if they still need theirs, and turn off the ones they don't:

1. On the dashboard, choose **Not used lately** or **Not used yet**. If you don't want to ask about them all, [narrow down the list](#finding-customers).
2. Choose **Ask if still needed** above the list. To ask about just one key, open it and choose that there.
3. Choose when you need to hear by, add a message if you like, and leave out anybody you don't want to ask. Nothing is sent until you choose **Send messages**.

You can ask about a key once there haven't been any calls for 90 days. If it's never been used, that's 90 days from when it was made, or from when your figures start if that's later. Keys marked as your own are left out.

Each person or group gets one message about all of their keys. Customers who [can't see theirs here](#keys-your-customers-cant-see) are emailed a link to answer from instead, and don't need an account. It goes to the address your team has put under **Who to write to**, or else the one in Azure. The link works for anyone who has it, but only for the keys you asked about.

| What happens | What it means for the key |
| --- | --- |
| They still need it | It stays on, and you can't ask about it again for a year |
| They don't need it | It's turned off straight away |
| Somebody uses it before they answer | It stays on, and you can ask again if it goes unused for another 90 days |
| They don't answer by the date | It stays on until your team decides. It's listed under **No answer**, where **Turn off these keys** turns off all of them, apart from any you leave out |

If a customer replies to you instead, open the key and answer for them.

Whoever has a key is told when it's turned off, and so is the address you asked if there is one. They can turn it back on themselves, on their API keys page or from the link in the email. It's still the same key, so they don't have to change anything in their systems.

If your usage figures are out of date, or nobody at all has made a call for three days, you can't ask anyone or turn off keys that nobody's answered about. Otherwise it could happen to one that's being used.

## Asking for a different plan

Customers can ask to move a key to any plan that your team has chosen to offer this way. There are none to start with. Open a plan on the dashboard and tick **Let customers ask to move to this plan**.

They're only shown plans that are published in Azure, aren't hidden, and have every API that their key can use now. Each has its limits, and its description from Azure. They choose one, say why they need it, and can withdraw the request until somebody answers. Each key can only have one request waiting.

### Answering a request

Requests wait in Discourse's review queue, which is for admins and moderators. Moderators can only see them if the `moderators` group is in both `discourse_apim_dashboard_groups` and `discourse_apim_manager_groups`. If it is, Discourse also reminds them about any that have been left for a while, as it does with flagged posts. Managers who aren't moderators can see on the dashboard that someone's waiting, but can't answer.

- **Approve and move the key** moves it to the new plan in Azure straight away. The key itself stays the same, so nothing that uses it has to change.
- **Turn down** asks you why. That's kept with the request, so it's there if they ask again.

Either way, whoever asked gets a private message, with the reason if you turned them down. The group in `discourse_apim_team_group` is in it too, so that they can reply.

Moving a key forgets the guide limit set for that key alone, as it was about the old plan. If you've said [who pays](#whos-paying) for the new plan, that replaces what was agreed for the key, unless it's one of your own.

A request can't be approved if the key has been turned off, or the plan no longer has every API that it can use. If the key is deleted in Azure, its request is closed.

## Keys people post

If someone pastes a working key into a post, title, private message, chat or invitation, it's replaced with `[API key removed]` before it's saved. That includes edits, posts waiting for approval, and anything sent by email or through Discourse's API. You can turn this off with `discourse_apim_remove_posted_keys`.

- Whoever wrote it gets a notification.
- Anyone else who can use the key gets an [alert](#alerts).
- [Your team](#what-your-team-is-told) is told, which matters most for keys that nobody here owns.
- The key's page says so until the key is replaced.

Your team can't send people their keys this way either, and a message to [lots of customers](#contacting-lots-of-customers-at-once) isn't sent at all if there's a key in it. Give the key an owner on the dashboard, and they can see it on their own page.

If the key was already in a post that someone then edits, other people may have copied it, so its owner is asked to replace it. [`s/find-posted-keys.rb`](../s/README.md) lists any others from before you installed the plugin.

The plugin recognises a key by its fingerprint, made with a secret that only your site has, so it still doesn't store the key. To make them it reads every key from Azure once a day, up to 100 in each update. Azure puts each of those reads in the service's activity log. If a key is changed in Azure rather than here, it can take a day to recognise the new one.

It doesn't look in:

- pictures and attached files
- profiles and group descriptions
- drafts, which only the person writing them can see
- the original of a message sent by email, which Discourse keeps for the groups in `view_raw_email_allowed_groups` (admins and moderators, unless you change it)

It recognises every key Azure makes, including your service's built-in one. That's the key Azure's own test console uses, and it works for every API, so if people could have read it in a post, replace it in the Azure portal, under **Subscriptions**. If you've set a key yourself in Azure, it needs at least 16 characters, and no punctuation other than `-`, `_`, `+`, `/` or `=`.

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

Your site has to be able to reach the address people call your APIs on. Discourse won't connect to a private one, so if yours is only on your own network, add its host name to the `allowed_internal_hosts` setting.

### Discussions

Each endpoint's page lists the latest topics that mention its address, up to the first parameter. **Ask a question** starts a topic with the address already in it, so it's listed there too. `discourse_apim_questions_category` sets which category it suggests.

## Asking your team for help

Choose the group that looks after your APIs in `discourse_apim_team_group`. Each key then has an **Ask for help** button, which starts a private message to that group with the key's plan, reference, status, calls in the last 30 days and most common errors filled in, but never the key. People can change any of it before they send it.

Someone with no key, and no plan they can choose, gets **Ask for a key** instead.

People only see the button if they're allowed to message the group. On the group's page, under **Manage > Interaction**, set "Who can message this group?" to everyone, or people who are new to your site won't see it.

## Asking an AI assistant

You can let people connect an AI assistant, such as Claude, ChatGPT or Codex, that looks things up here for them. A developer can ask why their calls failed yesterday, or have it write code that calls your API. Your team can ask who to contact this week, and why. It works through [Discourse's MCP server](https://meta.discourse.org/t/connecting-your-apps-to-discourse-mcp-server/411637), and it's off until you turn it on.

There are two permissions, and you choose which groups have each one:

| Permission | What an assistant can look up |
| --- | --- |
| `mcp:apim:read` | The keys that somebody and their groups have: plan, status, limit, calls, why any went wrong, and anything your team has asked them to do or answer. Also the API reference, for the APIs [they can see](#who-can-see-it). If they've also let it read topics here, that includes the ones about each endpoint. |
| `mcp:apim-customers:read` | What the dashboard says about every customer, including your team's notes, their usage by month and year, and API health. It only works for people who can see the dashboard. |

An assistant never gets a key, even if someone has written one in a note or an example, and neither permission lets it change anything. It isn't told who to write to about a customer, though one with no name in Azure goes by their email address.

> [!IMPORTANT]
> Whatever an assistant looks up goes to the company that runs it. With the second permission, that includes your customers' names and your notes about them, so check that you're allowed to share those before you turn it on.

To turn it on, open `/admin/config/mcp` as an admin, then:

1. Under **Settings**, turn on `mcp_server_enabled`, if it isn't already.
2. Under **Capabilities**, choose `mcp:apim:read` from the list, then **Enable visible** and **Save primitives**. If your team would like to ask about customers, do the same for `mcp:apim-customers:read`.
3. Under **Access**, give each group the permissions it should have. That includes admins, if they don't have them yet. `logged_in_users` is everyone with an account.

People then find **Ask your AI assistant about your usage** on their API keys page, with the address to connect to and a link to Discourse's steps for each assistant. The API reference and the dashboard have something similar. If someone had already connected an assistant, they need to log in to it again to use these.

They can see which assistants they've connected, and disconnect them, under **Preferences > Security**. Under **Activity** on the MCP page, admins can see whose assistants have looked things up and what kind of thing it was, but not what anyone asked.

## Beside topics and on user cards

When someone who can see the dashboard opens a topic, the keys of whoever started it are shown above the posts, with each one's plan, status and usage. In a private message, it's the keys of the customers in it, whoever started it. Everyone's user card shows theirs too. Nobody else is sent any of this.

That includes keys belonging to their groups. Up to three are shown, starting with any that need attention. [Your own team's](#your-own-team) accounts are left out, as they can be in lots of customers' groups.

If someone has no keys, they might have one that hasn't been given an owner here. So it suggests any that were made in Azure with an email address at the same domain as theirs, for a manager to give them. Your team's own domain doesn't count, and neither do any in `discourse_apim_shared_email_domains`.

## What your team is told

Members of `discourse_apim_team_group` who can see the dashboard get a notification when a key is:

- created, replaced, suspended, turned back on or moved to another plan here, and who by
- created, suspended, turned back on, moved to another plan or deleted in Azure
- [posted here](#keys-people-post), and who by
- turned off because the customer [doesn't need it any more](#keys-nobodys-using), or back on because they do after all

They also get one when someone [asks for a different plan](#asking-for-a-different-plan). Each of these opens that customer on the dashboard, if the key still exists. Turning off or replacing lots of unused keys together only sends one. Nobody is told about what they did themselves.

When an [API starts failing, or gets much slower than usual](#api-health), they're told once, however long it lasts. If it stops and starts again, they're only told again once it's been all right for a day.

More than five changes in Azure at once are sent as one, and so are problems with more than five APIs. You can turn all of these off with `discourse_apim_team_notices`.

The plugin can't tell who made a change in Azure. That's in your service's **Activity log** in the Azure portal.

## Who's paying

Azure doesn't record what you've agreed with each customer, so your team says so on the dashboard. Open a plan to set it for everyone on it, or a customer to set it only for them.

| Agreed | What your team might be told to contact them about |
| --- | --- |
| Paying | Reaching a limit, going over a guide, or being much busier than usual |
| Free | Any of those, or having [more than one key](#customers-with-more-than-one-key) on a limited plan |
| Our own | Nothing. They're left out of [customer health](#customer-health), [usage by month and year](#usage-by-month-and-year), and the customers in your team's summary too |
| Not known | Anything on [the list](#who-to-contact). They're also listed for your team to check, if they have no limit and made more calls in the last 30 days than your smallest plan allows |

Plans that anyone can join count as free unless you say otherwise.

## Finding customers

The dashboard's first tab lists every key, including suspended ones. You can search the list, and narrow it down with any of these together:

| Filter | Which keys it lists |
| --- | --- |
| Plan | Ones on that plan now. **No plan** is for keys that were made in Azure for one API, or for all of them |
| Paying or not | Ones your team has [agreed that with](#whos-paying) |
| API | Ones that can use it, whether or not they have. It's only there if customers can use more than one |
| Calls, 30 days | Ones that made that many calls in the last 30 days, including rejected calls |
| The buttons above the list | Ones with a certain [status](#statuses), or that your team still has something to do about |

The filters are kept in the page's address, unless you've pasted in something that looks like a key. So you can bookmark a list you use often, or send the link to anyone else who can see the dashboard. **Download CSV** only has the keys that are listed, so clear the filters first if you want them all.

### Contacting lots of customers at once

To tell customers about something like planned maintenance, narrow the list down to the ones it matters to, then choose **Contact customers** above it.

Admins, and managers who are moderators, can message everyone who has an account here:

- Each person or group gets one message, however many of the keys are theirs. People in one of those groups don't get another for their own key.
- Customers can't see who else you've written to. Replies only go to whoever sent the message.
- You can leave people out before you send it.
- The title is added to your team's [notes](#keeping-track) about each customer. For admins and whoever sent it, that's a link to the message.

You'll have to email the rest, so you can copy their addresses. Put them in Bcc, or they'll all see each other's. They're customers who:

- haven't joined, or can't see their key here yet
- have a group that nobody can message. To change that, open the group's page and look under **Manage > Interaction**.

Some customers can't be reached. Either the only address we know is one of your team's, or nobody can message the group that made the key. To fix that, open their key and fill in **Who to write to**. Keys marked as your own are left out.

Discourse limits how many messages other people can send in a day. So if you can see the dashboard but aren't staff, you get addresses for everyone.

### Whose key it is

Paste a key into the search box to see whose it is, and whether it works, has been turned off or has been replaced. That's useful when a customer sends you a call that isn't working, or a key turns up somewhere it shouldn't be. You can paste in the whole message, as long as it's no more than 1,000 characters.

The plugin recognises a key by its [fingerprint](#keys-people-post), then reads that one from Azure again in case it's been replaced since. If it doesn't recognise it, it reads all your keys again before saying that it isn't one of them. That can take a few minutes, and the answer appears by itself. Azure puts each of those reads in the service's activity log.

It only looks for keys like the ones Azure makes, which are 32 letters and numbers. It might not find one that you've set yourself in Azure, so search for the customer instead.

A key you've pasted in isn't stored or logged, and it's left out of the page's address.

## Who to contact

The dashboard's second tab lists customers your team might want to talk to, each with the reason, a plan that would suit them, and an email or message to start from. Nothing is sent until one of you sends it. Apart from the first two reasons, it's worked out from usage, so check before you get in touch.

| Listed under | When |
| --- | --- |
| Asked for a different plan | They're waiting for [an answer](#answering-a-request) |
| Haven't replaced their key | [Your team asked them to](#suspending-or-replacing-a-customers-key), by a date that's gone |
| Reached their limit | Azure blocked any of their calls in the last 90 days because they'd used up their limit. They're left out if they also use another key that allows enough, as they might only be testing with this one |
| Over their guide | They went over a guide limit this month, or in any of the three before |
| Taken off their plan | Their key was made here for a plan but isn't on one now, has no limit, and made more calls in the last 30 days than that plan allows |
| More than one key on a limited plan | See [below](#customers-with-more-than-one-key) |
| Much busier than usual | They made at least three times as many calls in the last 7 days as in any week from three months ago to one month ago, and at least 500 more. Someone who goes live stays here for about a month. Keys less than eight weeks old aren't included, and it needs 12 weeks of figures before it can tell |

Each customer is listed once, under the first of these that applies, with every reason beside it.

The plan it suggests is the smallest one on offer that allows enough calls and covers the same APIs. It can only suggest plans with a limit in Azure or a guide set here.

### Customers with more than one key

Someone who keeps reaching a free plan's limit could sign up again with another email address. So the plugin links keys that have the same:

- owner here
- email address in Azure, ignoring dots and anything after a `+`
- first and last name
- work email domain, which means any that isn't in `discourse_apim_shared_email_domains`. Add ones that people from different organisations use, such as a health service's.
- places that their calls come from, if you [turn that on](#comparing-where-calls-come-from)

Colleagues often have a key each, and that's fine. Linked keys are only listed if they made more successful calls between them than one key allows, with at least two of them making a tenth of that or more. That has to be within the time the plan's limit covers, such as 30 days, at any point in the last year.

The first four don't count for [your own team](#your-own-team), who might have made keys for lots of different customers.

### Comparing where calls come from

This is off until you turn on `discourse_apim_compare_callers`. IP addresses can be personal data, so first check that your privacy notice says you use them to spot misuse.

Once a day, the plugin asks Azure to compare the IP addresses in the service's logs over the last year. Two keys match if at least half of each one's calls came from the same addresses. It ignores addresses that more than three keys use, as those are usually a cloud provider's or a large network's, and keys that made fewer than 10 calls.

Azure sends back which keys match, and what share of their calls did. The addresses never leave Azure. This only works if your logs [include them](azure-setup.md#2-keep-the-services-logs). If you turn it off again, the plugin deletes what it was told.

### Keeping track

Anyone who can see the dashboard can add notes about a customer, which the customer never sees. A note can also take them off the list for a month, three months or a year. After that they're listed again if there's still a reason, or sooner if they ask for a different plan. Messages you've sent to [lots of customers at once](#contacting-lots-of-customers-at-once) are listed with the notes, and can't be deleted from there.

In many countries people can ask for a copy of what you hold about them, so only write what you'd be happy for them to read.

## Customer health

The dashboard's third tab is a report with a line for each organisation, for people who look after customers rather than the service. It has every organisation with a working key that's made any calls in the last 12 months, with the most calls first. Keys marked as your own are left out.

Anyone who can see the dashboard can open it whenever they like, print it, or download it with a column for each month.

| Column | What it shows |
| --- | --- |
| Organisation | What its keys are for, and who to write to. If there's no email address, it links to the person or group that has the key here |
| Agreed | [Who's paying](#whos-paying). An organisation is paying if any of its keys is |
| Calls | Successful calls in the last 12 months, compared with the 12 before. The chart has a bar for each month, and this month's is paler because it isn't over |
| Closest to limit | The most they've used of a limit before it reset, or of a guide in one month. It covers this month and the three before, as they might not have used much of this month's yet. If nothing limits the key they use most, there's no limit |
| What to do next | See [below](#what-to-do-next) |

### Which keys go together

Each key goes under the first of these that's known:

1. The organisation someone has typed in for it. If only one has been typed in for people at the same place, it's used for all of them.
2. The Discourse group it belongs to.
3. The work email domain of whoever has it.
4. Their email address, if it isn't a work one.
5. The key's name in Azure, if your team made it and hasn't said who it's for.

If your team made a key in Azure for someone, its name there is still used once they've joined. That's unless they have others with different names, or belong to a group.

If an organisation has more than one line, open a key from each and type in the same name.

### What to do next

| Suggestion | When |
| --- | --- |
| Answer their request | They've [asked for a different plan](#asking-for-a-different-plan) |
| Ask them again to replace their key | They haven't, by the date [your team gave them](#suspending-or-replacing-a-customers-key) |
| Offer a bigger plan | They reached their limit |
| Talk about a bigger plan | They're over their guide |
| Check what was agreed | They were taken off their plan |
| Ask about their keys | They have more than one key on a limited plan |
| Ask what's changed | They're much busier than usual |
| Find out what they've agreed to | They've made calls in the last 30 days, and nobody has said whether they pay |
| Check that everything's all right | A key is [unusually quiet](#alerts) |
| Turn off their key, or ask them again | Your team [asked if they still need it](#keys-nobodys-using), and they hadn't answered by the date |
| Ask if they still need it | They've made no calls for 30 days. Not for free customers, who might only have been trying it, or anyone you've already asked |
| Offer to help | A fifth or more of their calls in the last 30 days were rejected, and at least 20. Calls blocked at a limit don't count |

The first seven are the reasons for listing someone under [who to contact](#who-to-contact). Nothing is suggested about a key while it's been taken off that list.

## Usage by month and year

The dashboard's fourth tab has how many successful calls each organisation made in any month or year, for sending invoices and seeing who's come and gone. It includes keys that no longer work. They go together [in the same way](#which-keys-go-together) as in customer health.

Years start in the month chosen in `discourse_apim_year_start_month`. That's January, or April if your site's language is British English.

| Shown as | What it means |
| --- | --- |
| A year earlier | The same days of the year before, so a year that isn't over is only compared with the same part of the last one. It's left out if your figures don't go back that far, and for the first week of a month or year |
| New | They made their first successful call then. If your figures start less than 90 days before, there's no total, as they might have made others that we don't know about |
| Stopped | They made their last successful call then, and it was over 90 days ago |
| Above guide | Calls over their [guide limit](#limits), added up by key and month. It uses the guide they have now, even for older months. Limits that Azure enforces don't count, as it blocks any more |
| Our own systems | Calls with keys marked as your own, which aren't in any other figure |

Customers see the same for each of their keys, under **Calls by month and year**.

## API health

The dashboard's fifth tab says how each of your APIs has done in the last 7 days, compared with how it usually does, and what problems there have been in the last year. The number beside the tab's name is how many APIs have a problem now. The chart has a bar for each of the last 90 days, which is taller if calls took longer and red if there was a problem.

| Shown as | When |
| --- | --- |
| Calls failing | At least 20 calls failed in a day, which was a twentieth or more of them, and they were from at least a fifth of the keys used that day. Otherwise one customer's own trouble could look like the API's |
| Slower than usual | Calls took at least twice as long as usual for three days or more, and at least half a second. Today isn't counted until it's over |
| As usual | Neither of those |
| Not used lately | No calls in the last 7 days |
| Not enough figures to tell | It hasn't had 20 calls in any of the last 7 days, or in 28 days of the last year |

- A call has failed if the response code was 500 or over, or the caller hung up after waiting at least 10 seconds. Calls rejected for any other reason aren't the API's fault, so they don't count.
- Each API is only compared with itself, as some always take longer than others. What's usual is the middle one of its daily averages over the last year, so it takes about six months of being slow to count as usual.
- A problem lasts until there's a better day. Days with fewer than 20 calls are ignored, as they can't tell you much.
- Days are in UTC, and calls with a missing or wrong key aren't included.

**Download CSV** has every day of the last year for each API. The figures by day are kept for good, unless you delete the API in Azure.

These numbers came from replaying a year of calls to a real service. Like the ones for [alerts](#alerts), they're not settings yet.

### What customers are told

If an API is failing or slower than usual, customers whose keys can use it see that on their API keys page, so they know to look there before their own system. They're told which API it is, since when, and either what share of everyone's calls failed or how long calls are taking. They're never told how many calls anyone else makes, or about problems that are over.

If most of what's gone wrong with a key's calls since then was that API failing, the page and any [alert](#alerts) say it's probably why, instead of asking them to check their system.

You can turn this off with `discourse_apim_show_api_problems`. Your team still sees it all.

## Your team's summary

Members of `discourse_apim_team_group` who can see the dashboard get a summary of the whole service by email. It goes out at the same times as [reports](#reports), and only if those are turned on. It has:

- how many calls there were, compared with the period before
- who to contact, and why
- [how each API did](#api-health): its calls, how many worked, how long they took and any problems
- the ten customers with the most calls
- which keys were used for the first time, and which stopped being used

They get it as often as `discourse_apim_default_report_frequency` says, until they choose weekly, monthly or never under **Summary emails** on the dashboard. Other people who can see the dashboard only get it if they choose to.

## What's stored, and what isn't

Discourse's database gets:

- the names, descriptions and limits of your plans and APIs, and each API's definition
- each customer's name and email address from Azure
- the email address of anyone your team has invited to have a key, until they join or the invitation runs out
- each key's ID, name, plan and state, and a fingerprint to [recognise it by](#keys-people-post)
- how many calls each key made by day, hour and endpoint, how long they took, and the cause of those that went wrong
- how many calls each API had by day, how long they took, how many failed, and how many keys that was for
- which keys' calls come from the same places, but not where those are
- what each key is for and which organisation it's for
- your team's notes about customers, which messages went to lots of them, who to write to, and who's paying
- requests for a different plan, with why each customer wanted it and your answer
- why your team suspended a key, replaced it or asked for that, and the date you gave
- who your team has asked if they still need a key, by when, and what they said
- people's choices about reports, and your team's about plans, guides and examples

It never holds the keys themselves. They're fetched from Azure when they're needed, and aren't put in emails, notifications or logs. It doesn't read the web addresses or contents of requests in Azure's logs, because they can contain personal data. The IP addresses they came from are [compared in Azure](#comparing-where-calls-come-from), and never copied here.

The plugin only changes things in Azure when:

- someone gets a key, which creates a subscription, and a user if they don't have one
- someone replaces a key, which changes the old one, and the spare too if [your team does it for them](#suspending-or-replacing-a-customers-key) or [asked for that](#if-somebody-could-have-seen-the-spares)
- your team suspends a key or turns it back on
- a customer says they don't need a key, which suspends it, or turns it back on after that
- your team approves a request for a different plan, which moves the subscription to another product.
