# What it does

Everything the plugin does, with pictures. The customers in them are made up. [How it works](how-it-works.md) has the rules behind it all.

## For people using your APIs

On their own page and their groups' pages, they can:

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

![A group's API keys page. Its key is working, but above its guide limit. Below that are what it's for, how much of the guide has been used, buttons to ask for a different plan and to show or replace the key, a chart of its calls by day, the endpoints it called, the calls that were rejected with the reason for each, and a button to ask for help.](images/keys.png)

*A team's API keys page.*

## In the API reference

It's made from the definitions Azure already holds. People can:

- Read about each endpoint, and copy a request in curl, PowerShell, C#, Python or JavaScript with their own key filled in.
- Send a request from the page and see the response, for the endpoints you allow.
- See what's been said here about an endpoint, and ask about it.

![An endpoint's page in the API reference. It has the endpoint's address, a request to copy in five languages, a form to send one from the page, and the response that came back.](images/reference.png)

*An endpoint in the API reference, after sending a request from the page.*

## For your team

On a dashboard you can open to any group, they can:

- See who needs attention, and why.
- See a customer's plan, usage and any problems beside their topics and on their user card, without leaving the conversation.
- See who to talk to about their plan: customers who reach their limit, go over what they've agreed to, seem to be using several free keys, or are suddenly much busier. Each comes with the figures, a plan that would suit them and a message to start from.
- See how every organisation is doing in one report: what they use your APIs for, whether they pay, a year of calls, how close they are to their limit, and what to do next. Print it or download it whenever you like.
- See how much each organisation used in any month or year, who's new and who's stopped. Download it for sending invoices.
- See how each API is doing: how many calls work, how long they take compared with usual, and every problem in the last year. Hear about it when one starts failing or slows down.
- Record who's paying, which Azure doesn't, and keep notes about each customer.
- Approve or turn down requests for a different plan in Discourse's review queue. Approving one moves the key in Azure.
- Suspend a key, or replace one that isn't safe any more. If there's no hurry, ask its owner to replace it by a date, and see who has. They're told why each time.
- Replace lots of keys after a security problem. Ask everyone to do it by a date and see who's finished, and replace the ones that nobody's used for a year yourself.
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

![The dashboard's list of who to contact. Three made-up customers are listed: one reached their limit, one is over their guide, and one has two keys on a limited plan. Each has the figures behind that, whether they're paying, and buttons to email them or add a note. For the first two it says which plan would be enough.](images/contact.png)

*Who to contact, worked out from their usage.*

![The dashboard's customer health report. It starts with how many calls were made by paying customers, free ones and those nobody has recorded. Then there's a line for each made-up organisation, with what it uses the API for, who to write to, its plan, a small chart of its calls by month, how close it's come to its limit and what to do next, such as talking about a bigger plan.](images/health.png)

*The customer health report, with a line for each organisation.*

![The dashboard's usage page for the year so far. It starts with the number of successful calls and organisations compared with a year earlier, and how many are new or have stopped. Below are a table of calls by month, and a list of made-up organisations with whether they pay, a small chart, their calls and how many were above their guide.](images/usage.png)

*How much each organisation has used, for sending invoices.*

![A topic asking why calls come back with a 403. Above the first post, a box that only the team can see says that this person's key has reached its limit, when that resets, how many calls it's made and when the last one was.](images/topic.png)

*A customer's keys, beside their question.*
