# Roadmap

Legend: [x] done, [~] in progress, [ ] not started. Item codes (`R12`) are stable: never renumber or reuse them.

## Direction

Make this the best place to use an API that runs on Azure API Management (APIM), using what Discourse already does well: identity, teams, email, notifications and conversation. The people we design for are:

- NHS IT and integration staff, who look after a live clinical system, share responsibility across a team, and mostly want to know when something needs attention.
- Developers trying the API for the first time, who want a working call within minutes.
- The people running the service, who need to see problems before customers report them.

Guiding principles:

- Quiet by default. Regular reports are at the customer's chosen pace. Alerts are only for things they can act on.
- Answer "is it working?" first, on every page and in every email.
- Teams own keys, people come and go. Nothing important should depend on one person's inbox.
- Never put a key in an email, notification or log. Never show raw request addresses, which can contain postcodes.
- Say how fresh a figure is, and whether a limit is enforced by Azure or is for guidance.
- Every action that changes access is recorded, and reversible where possible.
- Never use the production APIM instance for development that writes (see [docs/test-apim-runbook.md](docs/test-apim-runbook.md)).

Moving to another gateway such as Apache APISIX is still likely one day. Keep Azure calls inside `services/`, but don't build an abstraction until there is a second gateway to support.

## Release 1 - See everything

- [ ] **R34 - Store daily usage** - one row per key per day, in Rails models. APIM returns a whole day for every key in one report call, so history can be backfilled and pages never wait for Azure. Covers R7 and R8.
- [ ] **R57 - Show every key a customer has** - including keys that give direct access to an API rather than through a plan, which the pages currently leave out.
- [ ] **R36 - Redesigned key page for people and teams** - opens with a plain sentence (working normally, last call 3 minutes ago), then usage against the limit, a daily chart, and the key. Built from Discourse's own components so it suits any theme, works on a phone, and meets WCAG 2.2 AA.
- [ ] **R35 - Usage against the limit** - used, limit, remaining, reset date, and the date the limit will be reached at the current rate. Azure's free plan resets every 30 days from sign up, not each calendar month, so work the date out per key.
- [ ] **R58 - Copy, hide and confirm** - keys are hidden until asked for, with a copy button. Ask people to confirm it's them first if they haven't recently, as Discourse does for account settings.
- [ ] **R43 - Replace a key without downtime** - every Azure key has a primary and a secondary. Guide people through switching to the spare, then replacing the old one. Azure's logs don't show which of the two a call used, so ask them to confirm the switch.
- [ ] **R59 - Choose how often you get usage reports** - weekly, monthly (default), only when something needs attention, or never. Set per person for each key or team, from the key page or straight from any report email without logging in.
- [ ] **R60 - Go-live watch** - a daily report for two weeks around a launch or upgrade, which then returns to the normal schedule by itself.
- [ ] **R40 - Usage reports** - calls this period and last, limit, rejected calls and anything unusual, readable in the email itself, with a CSV for those who want it. Sent on the first working day. If a key has had no calls, send one 'do you still need this?' and then stop. Until then, `s/monthly-usage-email.py` sends a basic version ([docs/monthly-usage-email.md](docs/monthly-usage-email.md)); retire it when this ships.
- [ ] **R61 - Send reports to a shared mailbox** - a team can add an address such as its integration team's, confirmed by a link sent to it.
- [ ] **R39 - Limit alerts** - at 75%, 90% and 100%, once each per period, by Discourse notification and email.
- [ ] **R62 - 'Has something broken?' alerts** - when a key that is normally busy goes quiet, or its rejected calls jump. Compare with the same weekday and hour, so nights, weekends and bank holidays don't set it off.

## Release 2 - Fix it yourself

- [ ] **R63 - Errors explained** - group rejected calls by cause and say what to do: wrong address, missing or wrong key, limit reached, or invalid measurements sent to a named endpoint. Needs the forum's managed identity to have read access to the APIM logs, which are kept for 30 days, so store daily totals.
- [ ] **R64 - Quick start** - a working request with your own key filled in, for curl, PowerShell, C#, Python and JavaScript, and a checklist that ticks itself off when the first call arrives.
- [ ] **R65 - Try it in the browser** - send a request from the page using the API's fictional child data endpoints, and see the response. Say clearly that it counts towards the limit, and never to enter real patient details.
- [ ] **R56 - API reference** - built from the OpenAPI definition APIM already holds, so it can't drift from the live API, with a link from each endpoint to its forum discussions.
- [ ] **R66 - Ask for help with the details attached** - starts a private message to the support team with the plan, recent error counts and affected endpoints filled in, and never the key.
- [ ] **R67 - Leaked key protection** - spot an API key pasted into a post or message before it's published, hide it, and offer to replace it. Compare fingerprints rather than storing keys.
- [ ] **R41 - Key and access notices** - tell the team when a key is created, replaced, suspended or changes plan, and who did it.

## Release 3 - Run it as a service

- [ ] **R37 - Service overview for staff** - every customer with plan, usage, trend, error rate and last call. Filter for those near a limit, failing, gone quiet or idle for a year. Includes CSV export.
- [ ] **R68 - Give every key an owner** - a worklist of keys with no owner, or owned by staff on a customer's behalf, each assigned to a Discourse group in one step.
- [ ] **R69 - Tell the people a change affects** - pick an endpoint and message only the teams that have used it recently. For changes with clinical safety implications, ask for confirmation, chase those who haven't replied, and keep the record.
- [ ] **R70 - Status and incidents** - a public page with availability and response times, and a banner on key pages during an incident or planned maintenance.
- [ ] **R71 - Monthly service report** - calls, availability, response times, new and lost customers, incidents and support volume, drafted automatically for the API's owner.
- [ ] **R51 - Request a different plan** - ask from the key page. Staff approve from Discourse's review queue, and the change is made in Azure.
- [ ] **R47 - Find a key's owner** - paste a key or Azure subscription ID to get its owner, plan and usage. For support and incident response.
- [ ] **R44 - Suspend or replace any key** - for staff, with a reason that is sent to the owner.
- [ ] **R72 - Customer details beside support topics** - staff see the poster's plan, usage and recent errors next to their topic.
- [ ] **R49 - List consumers by tier and usage band** - admin view and API to list users at a given tier and/or usage range (eg. "free tier, over 90% of quota", "paid tier, inactive 60 days").
- [ ] **R50 - Bulk contact** - from any R49 filter, message all matching users via Discourse group PM or email. Where possible, use the tier groups directly; for ad hoc filters, populate a temporary or automatic group and message that.
- [ ] **R52 - Audit log** - record every access-affecting action (issue, rotate, revoke, tier change, bulk message) in Discourse's staff action log.
- [ ] **R53 - Admin permissions** - allow a designated "API managers" group, not only full admins, to use the admin features.

## Release 4 - Go further

- [ ] **R73 - Alerts in Microsoft Teams** - send R39, R62 and incident alerts to a team's channel.
- [ ] **R74 - Test plan with canned responses** - predictable answers with no limit, for automated tests. APIM can return these without calling the real API.
- [ ] **R75 - Ask your AI assistant** - offer usage, errors and the API reference through Discourse's built-in MCP server, so developers can ask about them from their editor. Read-only, never returns keys, off by default.
- [ ] **R76 - Financial year summary** - April to March usage for each team, for budgets and contract renewals.
- [ ] **R77 - Retire idle keys** - ask owners of long unused keys whether they still need them, then suspend with notice. Fewer live keys means less to leak.
- [ ] **R46 - Key expiry** - optional maximum key age per tier with advance notice (R41) before expiry.
- [ ] **R45 - Key history** - keep a record of past credentials (fingerprint, created, rotated, revoked, by whom), never the raw secret, so old keys can still be attributed in usage history.
- [ ] **R48 - Tiers as Discourse groups** - admin maps each tier/plan to a Discourse group. Adding a user to the group provisions gateway access at that tier; removing them downgrades or revokes it. Driven by Discourse group membership events, with a periodic reconciliation job that reports and corrects drift.
- [ ] **R38 - Data Explorer queries** - ship example Data Explorer queries for common questions (top consumers, consumers near quota, inactive keys).
- [ ] **R5 - Support APIs using OAuth credentials**

## Housekeeping

- [ ] **R14 - Add agent instructions and validation commands** - `AGENTS.md` (or `agent-instructions.md` with pointers) naming read-first docs, invariants, and `s/test` / lint commands.
- [ ] **R15 - Add CI** - run specs and Discourse lint against the supported Discourse version, with actions pinned to commit SHAs.
- [ ] **R6 - Isolate plugin routes as a Rails engine**
- [ ] **R42 - Notification settings** - site settings for thresholds and templates; user opt-out respects Discourse notification preferences; all copy in locale files.
- [x] **R16 - De-duplicate the README roadmap** - the README links to this file.

## Later: another gateway

Not planned while the service stays on Azure.

- [ ] **R20 - Define a provider-neutral gateway interface** - a Ruby module/base class covering: list products/plans, find or create consumer, list a consumer's credentials, create/show/rotate/revoke credentials, set a consumer's tier, fetch usage for a period, and health check. Write it down in `spec/` with a shared vocabulary (consumer, plan/tier, credential, usage period) mapped to each provider's terms.
- [ ] **R21 - Wrap the existing Azure code as the Azure adapter** - move `AzureAPIM` behind the interface with no behaviour change; controllers call the interface only.
- [ ] **R22 - Provider selection via site settings** - a `gateway_provider` enum setting (`azure`, `apisix`) plus provider-scoped settings; validate settings strictly and surface misconfiguration in the admin UI rather than failing at request time.
- [ ] **R23 - Decide single-provider vs multi-provider per site** - evaluate whether a site can run Azure and APISIX side by side (eg. during migration), with each product/tier bound to one gateway. Record the decision in `spec/`.
- [ ] **R24 - Shared adapter conformance suite** - one RSpec shared example group that every adapter must pass, using WebMock fixtures for Azure and a disposable APISIX (via `s/apisix`) for integration runs.
- [ ] **R25 - Store gateway identity per record** - custom fields (or the R7 models) record which provider and gateway instance a consumer/credential belongs to, so data from multiple or replaced gateways is never confused.
- [ ] **R26 - Gateway-neutral admin smoke test** - generalise `s/azure-smoke-test.rb` so it exercises every interface call against the configured provider and reports permission/connectivity per call, read-only.
- [ ] **R27 - APISIX Admin API client** - authenticated client for the Admin API (`/apisix/admin/...`) with timeouts, error mapping, and the admin key held in a secret site setting. Target APISIX 3.x.
- [ ] **R28 - Map the data model to APISIX** - Discourse user or customer group ↔ APISIX consumer; tier ↔ consumer group (carrying `limit-count` quota and `limit-req` rate plugins); product ↔ route/service set gated by `consumer-restriction`; credential ↔ consumer credential (`key-auth`). Document the mapping alongside the existing Azure data model in the README.
- [ ] **R29 - Self-service key issue on APISIX** - parity with the current Azure "sign up" flow: create consumer and `key-auth` credential, show the key once, store only a reference/fingerprint in Discourse.
- [ ] **R30 - APISIX usage collection** - APISIX has no built-in per-consumer usage report, so choose and implement a source: Prometheus metrics (consumer-labelled counters) or a logger plugin (`http-logger` / `clickhouse-logger`) into a store the plugin queries. Record the choice and its accuracy limits in `spec/`.
- [ ] **R31 - Monthly quota semantics on APISIX** - `limit-count` uses a rolling time window, not calendar months. Decide how to align quotas with the monthly billing period (eg. scheduled counter reset, or Redis-backed counter keyed by month) and make the Discourse-displayed "remaining" figure match what the gateway enforces.
- [ ] **R32 - Secret handling on APISIX** - enable APISIX data encryption for credentials, confirm what the Admin API returns for stored keys, and decide whether "show credentials" is possible at all or keys are display-once.
- [ ] **R33 - Local APISIX development stack** - extend `apisix-docker-compose.yml` with a mock upstream, seed script for test consumer groups/routes, and a runbook equivalent to `docs/test-apim-runbook.md`.
- [ ] **R54 - Additional open-source gateways** - assess Kong OSS, Tyk OSS, or Gravitee against the R20 interface once the APISIX adapter is stable.
- [ ] **R55 - Migration tooling** - move consumers, tiers, and history from an Azure instance to APISIX without users needing to re-register (new keys issued with notice, or keys imported where the gateway allows).
- [ ] **R11 - Point the repository at the new fork** - update `plugin.rb` `url`, `authors`, `about`, README links, and the `origin` remote. Keep RCPCH attribution and the existing MIT copyright line.
- [ ] **R12 - Choose a neutral plugin name and settings prefix** - decide whether to keep `discourse-apim` / `discourse_apim_*`; if renamed, provide a settings and custom-field migration for existing installs.
- [ ] **R13 - Replace RCPCH-specific copy and assumptions** - remove hard-coded "Digital Growth Charts" wording, the "weird Azure default product" special case, and similar from the generic path; move them to configuration.

## Done, or covered by another item

- [x] **R1 - Combine customers with old and new subscriptions into a single row in the CSV** - no longer needed: the CSV report was removed in GitHub #10. R37 replaces it.
- [x] **R3 - Show existing API credentials to paying customers** - done in GitHub #11.
- [x] **R10 - Investigate why `SimpleList` cannot accept a list directly** - no longer needed: the list it was for was removed in GitHub #10.
- [~] **R2 - Show monthly API usage for paying customers** - group members can see usage for the current subscription year (GitHub #12). Monthly figures are part of R36.
- [ ] **R4 - Regenerate API credentials, preserving old keys for reference where appropriate** - covered by R43, R44 and R45.
- [ ] **R7 - Store usage data as Rails models so it can be queried in Data Explorer** - covered by R34.
- [ ] **R8 - Store a "last updated" timestamp for usage data and display it in the UI** - covered by R34 and R36.
- [ ] **R9 - Add a lifecycle integer and two-phase updates to guarantee consistent usage data** - unlikely to be needed: R34 replaces each day's rows in one transaction.
