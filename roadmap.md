# Roadmap

Legend: [x] done, [~] in progress, [ ] not started. Item codes (`R12`) are stable: never renumber or reuse them.

## Next, for Marcus

- [ ] **R86 - Check RCPCH's Azure account** - important, and it needs somebody with access to Azure. It isn't about this plugin, so the details are in `.private/azure/README.md`, which Git ignores.

## Direction

Make this the best place to use an API that runs on Azure API Management (APIM), using what Discourse already does well: identity, teams, email, notifications and conversation. The people we design for are:

- IT and integration staff who look after a live system, such as a hospital's, share responsibility across a team, and mostly want to know when something needs attention.
- Developers trying the API for the first time, who want a working call within minutes.
- The people running the service, who need to see problems before customers report them.
- The people who look after its customers, who need to know who to talk to and why. They shouldn't have to learn Azure to find out.

Guiding principles:

- Quiet by default. Regular reports are at the customer's chosen pace. Alerts are only for things they can act on.
- Answer "is it working?" first, on every page and in every email.
- Teams own keys, people come and go. Nothing important should depend on one person's inbox.
- Never put a key in an email, notification or log. Never show raw request addresses, which can contain postcodes. Never copy callers' IP addresses out of Azure.
- Say how fresh a figure is, and whether a limit is enforced by Azure or is for guidance.
- Every action that changes access is recorded, and reversible where possible.
- Never use the production APIM instance for development that writes (see [docs/test-apim-runbook.md](docs/test-apim-runbook.md)).

Moving to another gateway such as Apache APISIX is still likely one day. Keep Azure calls inside `services/`, but don't build an abstraction until there is a second gateway to support.

## Release 1 - See everything

- [x] **R34 - Store daily usage** - one row per key per day, kept for good, and one per hour for the last 40 days. Pages never wait for Azure, and history outlasts the logs. Covers R7 and R8.
- [x] **R57 - Show every key a customer has** - including keys that give direct access to an API rather than through a plan, which the pages used to leave out.
- [x] **R36 - Redesigned key page for people and teams** - opens with a plain sentence (working normally, last call 3 minutes ago), then usage against the limit, a daily chart, and the key. Built from Discourse's own components so it suits any theme, works on a phone, and meets WCAG 2.2 AA.
- [x] **R35 - Usage against the limit** - used, limit, remaining, reset date, and the date the limit will be reached at the current rate. Azure's quotas reset a set time after the key was created, not each calendar month, so the date is worked out per key. Admins can also set guide limits, which never block anyone.
- [x] **R58 - Copy, hide and confirm** - keys are hidden until asked for, with a copy button. People confirm it's them first if they haven't recently, as Discourse does for account settings.
- [x] **R43 - Replace a key without downtime** - every Azure key has a primary and a secondary. People are guided through switching to the spare, then replacing the old one. Azure's logs don't show which of the two a call used, so they're asked to confirm the switch.
- [x] **R59 - Choose how often you get usage reports** - weekly, monthly (default), only when something needs attention, or never. Each person chooses for each team, from the key page or straight from any report email without logging in.
- [x] **R60 - Go-live watch** - a daily report for two weeks around a launch or upgrade, which then returns to the normal schedule by itself.
- [x] **R40 - Usage reports** - calls this period and last, limit, rejected calls and anything unusual, readable in the email itself. Sent on the first working day. If a key has had no calls, people get one 'do you still need this?' and then nothing until it's used again. `s/monthly-usage-email.py` sends a basic version for services that can't use this yet ([docs/monthly-usage-email.md](docs/monthly-usage-email.md)).
- [x] **R61 - Send reports to a shared mailbox** - a team can add an address such as its integration team's, confirmed by a link sent to it.
- [x] **R39 - Limit alerts** - at 75%, 90% and 100%, once each per period, by Discourse notification and email.
- [x] **R62 - 'Has something broken?' alerts** - when a key that is normally busy goes quiet, or its rejected calls jump. Each key is compared with its own last four weeks at the same day and hour, so nights and weekends don't set it off. If lots of customers go quiet at once, staff are told instead.
- [x] **R37 - Service overview for staff** - every customer with plan, usage, trend, error rate and last call, and who needs attention first. Filter for those failing, gone quiet, near a limit or not used lately. Includes CSV export. Open to any group you choose.
- [x] **R78 - Read usage from Azure's logs** - Microsoft retires the ready-made reports [on 15 March 2027](https://learn.microsoft.com/en-us/azure/api-management/breaking-changes/analytics-dashboard-retirement-march-2027). The plugin only uses them while it can't read the logs. `s/monthly-usage-email.py` always does, and stops working then.

## Release 2 - Fix it yourself

- [x] **R63 - Errors explained** - rejected calls are grouped by endpoint and cause, with what to do about each, such as a wrong address, a limit reached, or values an endpoint won't accept. The logs have the endpoint and response code of every call, and a reason for those Azure itself turned away. Totals are kept by day for 400 days, as the logs may only be kept for 30.
- [x] **R64 - Quick start** - a working request with your own key filled in, for curl, PowerShell, C#, Python and JavaScript, and a checklist that ticks itself off when the first call arrives.
- [x] **R65 - Try it in the browser** - send a request from the page and see the response, for the endpoints an admin allows. It says that this counts towards the limit, and never to enter details about a real person.
- [x] **R56 - API reference** - built from the OpenAPI definitions APIM already holds, so it can't drift from the live API, with the forum's discussions about each endpoint.
- [x] **R66 - Ask for help with the details attached** - starts a private message to the team with the plan, usage and most common errors filled in, and never the key.
- [x] **R67 - Leaked key protection** - takes a key out of a post, message or chat before it's saved, and tells whoever wrote it and whoever owns it. Keys are recognised by their fingerprints, so they're still never stored.
- [x] **R41 - Key and access notices** - the team is told when a key is created, replaced, suspended, posted or moved to another plan. For changes made in Azure, only the service's activity log says who did it.

## Release 3 - Know your customers

- [x] **R79 - Who to contact** - customers who reach a limit, go over a guide, seem to have more than one key on a limited plan, have been taken off their plan, or are suddenly much busier. Each comes with the figures, a plan that would suit them, and an email or message to start from. A note can take someone off the list for a while.
- [x] **R80 - Who's paying** - Azure doesn't record it, so the team does, for a plan or for one customer. Marking a key as the team's own keeps it off the list of who to contact.
- [x] **R85 - Customer health report** - a line for every organisation, with what they use your APIs for, whether they pay, a year of calls, how close they've come to their limit, any problems and what to do next. It's always up to date, and can be printed or downloaded, so people who look after customers don't have to ask for figures.
- [x] **R81 - What each key is for** - people say which organisation they're from and what they'll use a key for before they get one. Anyone who hasn't said is asked on their keys page and in their reports.
- [x] **R82 - Endpoints each key uses** - on the customer's own page as well as the dashboard, for the last month, three months or year.
- [x] **R53 - Admin permissions** - `discourse_apim_dashboard_groups` chooses who can see the dashboard, and `discourse_apim_manager_groups` who can make changes there too.
- [~] **R71 - Monthly service report** - a weekly or monthly email for the team, with calls, who to contact, how each API did, the biggest customers, and keys that started or stopped being used. How each API did is its response times, how many calls worked, and any problems. That's on the dashboard too, for any day in the last year. Still to do: how many people asked for help.

## Release 4 - Run it as a service

- [x] **R68 - Give every key an owner** - the dashboard lists every key that its customer can't see, because it has no owner or only the team has it. Each can be given to a person or group, or to someone invited by email, who gets it when they join. Admins can invite everyone on the list at once.
- [ ] **R83 - Spot keys used in web pages** - anyone who opens a page can copy the key in it. Browsers check with an API just before they call it, and Azure logs those checks, so we can tell which keys are used that way. Ask the owner to call from their own server instead, and show the team. Azure can do the comparing, as it does for R79.
- [ ] **R69 - Tell the people a change affects** - pick an endpoint and message only the teams that have used it recently, which R82 now records. For changes with clinical safety implications, ask for confirmation, chase those who haven't replied, and keep the record.
- [~] **R70 - Status and incidents** - customers see on their keys page when an API they use is slow or failing, and the team gets a notification. Still to do: a public page with availability and response times, and a banner for planned maintenance.
- [x] **R51 - Request a different plan** - customers ask from the key page, for the plans the team has chosen to offer that way. The team answers from Discourse's review queue. Approving a request moves the key in Azure, and the key itself stays the same.
- [x] **R47 - Find a key's owner** - paste a key into the dashboard's search to see whose it is and whether it still works, with their plan and usage. For support, and for when a key turns up somewhere it shouldn't. Azure's subscription IDs can be searched for too.
- [x] **R44 - Suspend or replace any key** - the team can suspend a key and turn it back on, replace one that isn't safe, or ask its owner to replace it by a date. The owner is told why. The dashboard lists everyone who's been asked, and says who to contact again once the date has gone.
- [x] **R72 - Customer details beside support topics** - the team sees the plan, usage and any problems of whoever started a topic, above the posts and on user cards. If someone has no keys, it suggests ones with no owner from the same email domain.
- [x] **R49 - List consumers by tier and usage band** - the dashboard filters by plan, API, number of calls, who's paying and status, such as near a limit or not used lately. A filtered list can be downloaded, bookmarked or shared.
- [x] **R50 - Bulk contact** - the team can write to everyone on a filtered list from the dashboard, such as everyone who can use one API. People and groups with an account get a message each, so they can't see who else had one, and the team gets email addresses for the rest. Each message is listed with the notes about that customer.
- [x] **R52 - Audit log** - every action that affects access (creating, showing, replacing, suspending, moving and reassigning keys, and changing plans) is in Discourse's staff action log. New actions need to do the same.

## Release 5 - Go further

- [ ] **R73 - Alerts in Microsoft Teams** - send R39, R62 and incident alerts to a team's channel.
- [ ] **R74 - Test plan with canned responses** - predictable answers with no limit, for automated tests. APIM can return these without calling the real API.
- [x] **R75 - Ask your AI assistant** - developers can ask theirs about their usage, why calls failed and how to call an API, and the team can ask about customers and how each API is doing. It uses Discourse's built-in MCP server, is off by default, and never returns a key or changes anything.
- [x] **R76 - Usage by month and year** - successful calls by each organisation in any month or financial year, compared with a year earlier, with who's new and who's stopped. The team can download it for invoices. Customers see every month and year of their own, for budgets.
- [x] **R77 - Retire idle keys** - the team can ask customers if they still need keys that haven't been used for 90 days. They answer on their keys page, or from an email without an account. A key is turned off if they don't need it, or if the team decides to because nobody answered by the date. Customers can turn it back on themselves. Fewer live keys means less to leak.
- [ ] **R46 - Key expiry** - optional maximum key age per tier with advance notice (R41) before expiry.
- [ ] **R45 - Key history** - keep a record of past credentials (fingerprint, created, rotated, revoked, by whom), never the raw secret, so old keys can still be attributed in usage history.
- [ ] **R48 - Tiers as Discourse groups** - admin maps each tier/plan to a Discourse group. Adding a user to the group provisions gateway access at that tier; removing them downgrades or revokes it. Driven by Discourse group membership events, with a periodic reconciliation job that reports and corrects drift.
- [ ] **R38 - Data Explorer queries** - ship example Data Explorer queries for common questions (top consumers, consumers near quota, inactive keys).
- [ ] **R5 - Support APIs using OAuth credentials**

## Housekeeping

- [x] **R14 - Add agent instructions and validation commands** - what to read first, what must stay true and what to run before a commit, in [agent-instructions.md](agent-instructions.md).
- [x] **R15 - Add CI** - Discourse's own checks for plugins run the specs and lint against the newest Discourse on every change and once a week. Another workflow keeps a branch for sites on older versions.
- [x] **R6 - Isolate plugin routes as a Rails engine**
- [~] **R42 - Notification settings** - reports and alerts can each be turned on or off, people choose how often they hear from us, and all wording is in locale files. Still to do: settings for the thresholds, and for the wording of each email.
- [x] **R16 - De-duplicate the README roadmap** - the README links to this file.
- [ ] **R84 - Stop using Azure's reports** - once they've gone, on 15 March 2027, take out the code that reads them (see R78) and `s/monthly-usage-email.py`.

## House-Style Audit

Audit date: 2026-12-26. Checked against [house-style's](https://github.com/pacharanero/house-style) standards for new repos, agents, security, licensing, scripts, repo presentation, CI, dependencies, specs, writing, interfaces, clinical safety and Discourse plugins. Items here have their own codes, `HS-1` onwards, which never change either.

What's already good: agent instructions with thin pointers to them, small scripts in `s/`, stable roadmap codes, Discourse's own checks on every change, browser tests written around what people do, and made-up customers in every test and picture.

### P1 - Security and safe maintenance

- [ ] **HS-1 - Protect the `live` branch** - forums install whatever's on it, but GitHub has no rules for it, so it can be force-pushed or deleted. `ci.md` asks for both to be blocked and for checks to pass. The first push needs to go through before the checks can be required. Done when a ruleset covers `live`, and "Automatically delete head branches" is on.
- [ ] **HS-2 - Say how to report a security problem** - this plugin handles API keys and its repository is public, but there's no `SECURITY.md` and GitHub's private reporting is off. `new-repos.md` and `security.md` ask for a policy. Done when both are in place, and say which versions get fixes.
- [ ] **HS-3 - Have GitHub look for secrets** - secret scanning and push protection are off, and both are free for public repositories. Done when they're on and any old alerts have been dealt with.
- [ ] **HS-4 - Limit what the checks can do** - `.github/workflows/discourse-plugin.yml` doesn't set `permissions`, so it gets the repository's default. `ci.md` asks for `contents: read`. Done when that's set, the checks still pass, and Zizmor only reports the version tags we've chosen to keep.

### P2 - Fix soon

- [ ] **HS-5 - Close off the APISIX trial** - while `s/apisix` is running, `apisix-docker-compose.yml` lets anyone on the same network read and change its database without a password, as etcd listens on `0.0.0.0:2379`. The admin API in `apisix.conf` listens everywhere too. The etcd image is from `bitnamilegacy`, which no longer gets updates. Done when only the gateway can be reached from other machines and etcd comes from a maintained image, or when the trial is taken out until R27.
- [ ] **HS-6 - Add a `SAFETY.md`** - suspending, replacing or moving a key can stop a clinical system's calls. The safeguards are in `agent-instructions.md` and `docs/how-it-works.md`, but nobody looking for hazards would find them there. `clinical-safety.md` asks for one page in the root, with a decision on whether medical device rules apply. Done when it lists the hazards and their safeguards, and somebody responsible has agreed it.
- [ ] **HS-7 - Ignore `.private/` everywhere** - it's only ignored in one copy of the repository, through `.git/info/exclude`, so in a fresh clone it could be committed by mistake. `private-workspace.md` asks for `/.private` in `.gitignore`. Done when it's there.
- [ ] **HS-8 - Get to the quick start sooner** - in `README.md` it comes after 37 bullet points and seven pictures. `repo-presentation.md` asks for it near the top, with three to five main features. Done when the README has a short list and the full one is in `docs/`.
- [ ] **HS-9 - Update what GitHub says about the repository** - its description is "RCPCH API key management within Discourse", which no longer fits, and it has no topics or preview picture. Done when the description matches the README's first line and there are three to eight topics.

### P3 - Polish

- [ ] **HS-10 - Add a few small files and sections** - an `.editorconfig`, a "Contributing" line in `README.md`, badges for the checks and licence, and a "Publicity" section in `agent-instructions.md`.
- [ ] **HS-11 - Decide how to update the linters** - there's no `.github/dependabot.yml`. Nothing in `package.json` or the `Gemfile` reaches a forum, and the versions follow Discourse's. Done when `agent-instructions.md` says to use `pnpm update-skeleton`, or Dependabot is set up.

### Deliberately different

- GitHub workflows are called by version tag, not commit SHA, and the branch is `live`, not `main`. `agent-instructions.md` says why.
- Commit messages use Discourse's prefixes.
- There are no releases or changelog, because forums install a branch.
- Source files don't have licence headers, as Discourse's plugins don't. The [MIT licence](LICENSE) covers everything, including the docs.
- The standards for Rust, docs sites, presentations, skills and desktop apps don't apply.

## Later: another gateway

Not planned while the service stays on Azure.

- [ ] **R20 - Define a provider-neutral gateway interface** - a Ruby module/base class covering: list products/plans, find or create consumer, list a consumer's credentials, create/show/rotate/revoke credentials, set a consumer's tier, fetch usage for a period, and health check. Write it down in `spec/` with a shared vocabulary (consumer, plan/tier, credential, usage period) mapped to each provider's terms.
- [ ] **R21 - Wrap the existing Azure code as the Azure adapter** - move `AzureApim` behind the interface with no behaviour change; controllers call the interface only.
- [ ] **R22 - Provider selection via site settings** - a `gateway_provider` enum setting (`azure`, `apisix`) plus provider-scoped settings; validate settings strictly and surface misconfiguration in the admin UI rather than failing at request time.
- [ ] **R23 - Decide single-provider vs multi-provider per site** - evaluate whether a site can run Azure and APISIX side by side (eg. during migration), with each product/tier bound to one gateway. Record the decision in `spec/`.
- [ ] **R24 - Shared adapter conformance suite** - one RSpec shared example group that every adapter must pass, using WebMock fixtures for Azure and a disposable APISIX (via `s/apisix`) for integration runs.
- [ ] **R25 - Store gateway identity per record** - custom fields (or the R7 models) record which provider and gateway instance a consumer/credential belongs to, so data from multiple or replaced gateways is never confused.
- [ ] **R26 - Gateway-neutral admin smoke test** - generalise `s/azure-smoke-test.rb` so it exercises every interface call against the configured provider and reports permission/connectivity per call, read-only.
- [ ] **R27 - APISIX Admin API client** - authenticated client for the Admin API (`/apisix/admin/...`) with timeouts, error mapping, and the admin key held in a secret site setting. Target APISIX 3.x.
- [ ] **R28 - Map the data model to APISIX** - Discourse user or customer group ↔ APISIX consumer; tier ↔ consumer group (carrying `limit-count` quota and `limit-req` rate plugins); product ↔ route/service set gated by `consumer-restriction`; credential ↔ consumer credential (`key-auth`). Document the mapping alongside Azure's names in [docs/how-it-works.md](docs/how-it-works.md).
- [ ] **R29 - Self-service key issue on APISIX** - parity with the current Azure "sign up" flow: create consumer and `key-auth` credential, show the key once, store only a reference/fingerprint in Discourse.
- [ ] **R30 - APISIX usage collection** - APISIX has no built-in per-consumer usage report, so choose and implement a source: Prometheus metrics (consumer-labelled counters) or a logger plugin (`http-logger` / `clickhouse-logger`) into a store the plugin queries. Record the choice and its accuracy limits in `spec/`.
- [ ] **R31 - Monthly quota semantics on APISIX** - `limit-count` uses a rolling time window, not calendar months. Decide how to align quotas with the monthly billing period (eg. scheduled counter reset, or Redis-backed counter keyed by month) and make the Discourse-displayed "remaining" figure match what the gateway enforces.
- [ ] **R32 - Secret handling on APISIX** - enable APISIX data encryption for credentials, confirm what the Admin API returns for stored keys, and decide whether "show credentials" is possible at all or keys are display-once.
- [ ] **R33 - Local APISIX development stack** - extend `apisix-docker-compose.yml` with a mock upstream, seed script for test consumer groups/routes, and a runbook equivalent to `docs/test-apim-runbook.md`.
- [ ] **R54 - Additional open-source gateways** - assess Kong OSS, Tyk OSS, or Gravitee against the R20 interface once the APISIX adapter is stable.
- [ ] **R55 - Migration tooling** - move consumers, tiers, and history from an Azure instance to APISIX without users needing to re-register (new keys issued with notice, or keys imported where the gateway allows).
- [ ] **R11 - Point the repository at the new fork** - update `plugin.rb` `url`, `authors`, `about`, README links, and the `origin` remote. Keep RCPCH attribution and the existing MIT copyright line.
- [ ] **R12 - Choose a neutral plugin name and settings prefix** - decide whether to keep `discourse-apim` / `discourse_apim_*`; if renamed, provide a settings and custom-field migration for existing installs.
- [x] **R13 - Replace RCPCH-specific copy and assumptions** - no wording, settings or defaults are about growth charts.

## Done, or covered by another item

- [x] **R1 - Combine customers with old and new subscriptions into a single row in the CSV** - no longer needed: the CSV report was removed in GitHub #10. R37 replaces it.
- [x] **R3 - Show existing API credentials to paying customers** - done in GitHub #11.
- [x] **R10 - Investigate why `SimpleList` cannot accept a list directly** - no longer needed: the list it was for was removed in GitHub #10.
- [x] **R2 - Show monthly API usage for paying customers** - part of R36.
- [~] **R4 - Regenerate API credentials, preserving old keys for reference where appropriate** - R43 replaces them. Keeping a reference to old ones is R45.
- [x] **R7 - Store usage data as Rails models so it can be queried in Data Explorer** - done in R34.
- [x] **R8 - Store a "last updated" timestamp for usage data and display it in the UI** - done in R34 and R36.
- [x] **R9 - Add a lifecycle integer and two-phase updates to guarantee consistent usage data** - not needed. Each update writes over the same rows, so running it again can't count a call twice.
