# Roadmap

Legend: [x] done, [~] in progress, [ ] not started. Item codes (`R12`) are stable: never renumber or reuse them.

## Direction

This plugin is being forked out of RCPCH ownership and grown into a general-purpose API developer portal inside Discourse. Discourse supplies identity, groups, notifications, email, and messaging; the plugin connects them to an API gateway.

Guiding principles:

- Gateway-agnostic core. Controllers, jobs, and UI talk to a provider-neutral gateway interface, never to Azure or APISIX directly. Each provider is an adapter.
- Apache APISIX is the primary open-source target. Azure API Management stays supported as a second adapter for as long as it is practical.
- Discourse groups are the source of truth for tiers and access. Gateway state is provisioned from group membership, not edited by hand.
- Every admin action that changes access (key rotation, revocation, tier change) is audited and reversible where possible.
- Never use a production gateway or real customer keys for development or tests (see [docs/test-apim-runbook.md](docs/test-apim-runbook.md)).

## Carried over

### From README.md

- [x] **R1 - Combine customers with old and new subscriptions into a single row in the CSV** - no longer needed: the CSV report was removed in #10. R37 replaces it.
- [~] **R2 - Show monthly API usage for paying customers (members of the appropriate Discourse group)** - group members can see usage for the current subscription year (#12). Monthly figures are part of R36.
- [x] **R3 - Show existing API credentials to paying customers** - done in #11.
- [ ] **R4 - Regenerate API credentials, preserving old keys for reference where appropriate** - expanded by R43-R46.
- [ ] **R5 - Support APIs using OAuth credentials**

### From TODOs in code

- [ ] **R6 - Isolate plugin routes as a Rails engine**
- [ ] **R7 - Store usage data as Rails models so it can be queried in Data Explorer** - prerequisite for R34.
- [ ] **R8 - Store a "last updated" timestamp for usage data and display it in the UI**
- [ ] **R9 - Add a lifecycle integer and two-phase updates to guarantee consistent usage data**
- [x] **R10 - Investigate why `SimpleList` cannot accept a list directly** - no longer needed: the list it was for was removed in #10.

## Fork housekeeping

- [ ] **R11 - Point the repository at the new fork** - update `plugin.rb` `url`, `authors`, `about`, README links, and the `origin` remote. Keep RCPCH attribution and the existing MIT copyright line.
- [ ] **R12 - Choose a neutral plugin name and settings prefix** - decide whether to keep `discourse-apim` / `discourse_apim_*`; if renamed, provide a settings and custom-field migration for existing installs.
- [ ] **R13 - Replace RCPCH-specific copy and assumptions** - remove hard-coded "Digital Growth Charts" wording, the "weird Azure default product" special case, and similar from the generic path; move them to configuration.
- [ ] **R14 - Add agent instructions and validation commands** - `AGENTS.md` (or `agent-instructions.md` with pointers) naming read-first docs, invariants, and `s/test` / lint commands.
- [ ] **R15 - Add CI** - run specs and Discourse lint against the supported Discourse version, with actions pinned to commit SHAs.
- [x] **R16 - De-duplicate the README roadmap** - the README links to this file.

## Gateway abstraction

- [ ] **R20 - Define a provider-neutral gateway interface** - a Ruby module/base class covering: list products/plans, find or create consumer, list a consumer's credentials, create/show/rotate/revoke credentials, set a consumer's tier, fetch usage for a period, and health check. Write it down in `spec/` with a shared vocabulary (consumer, plan/tier, credential, usage period) mapped to each provider's terms.
- [ ] **R21 - Wrap the existing Azure code as the Azure adapter** - move `AzureAPIM` behind the interface with no behaviour change; controllers call the interface only.
- [ ] **R22 - Provider selection via site settings** - a `gateway_provider` enum setting (`azure`, `apisix`) plus provider-scoped settings; validate settings strictly and surface misconfiguration in the admin UI rather than failing at request time.
- [ ] **R23 - Decide single-provider vs multi-provider per site** - evaluate whether a site can run Azure and APISIX side by side (eg. during migration), with each product/tier bound to one gateway. Record the decision in `spec/`.
- [ ] **R24 - Shared adapter conformance suite** - one RSpec shared example group that every adapter must pass, using WebMock fixtures for Azure and a disposable APISIX (via `s/apisix`) for integration runs.
- [ ] **R25 - Store gateway identity per record** - custom fields (or the R7 models) record which provider and gateway instance a consumer/credential belongs to, so data from multiple or replaced gateways is never confused.
- [ ] **R26 - Gateway-neutral admin smoke test** - generalise `s/azure-smoke-test.rb` so it exercises every interface call against the configured provider and reports permission/connectivity per call, read-only.

## Apache APISIX adapter

- [ ] **R27 - APISIX Admin API client** - authenticated client for the Admin API (`/apisix/admin/...`) with timeouts, error mapping, and the admin key held in a secret site setting. Target APISIX 3.x.
- [ ] **R28 - Map the data model to APISIX** - Discourse user or customer group ↔ APISIX consumer; tier ↔ consumer group (carrying `limit-count` quota and `limit-req` rate plugins); product ↔ route/service set gated by `consumer-restriction`; credential ↔ consumer credential (`key-auth`). Document the mapping alongside the existing Azure data model in the README.
- [ ] **R29 - Self-service key issue on APISIX** - parity with the current Azure "sign up" flow: create consumer and `key-auth` credential, show the key once, store only a reference/fingerprint in Discourse.
- [ ] **R30 - APISIX usage collection** - APISIX has no built-in per-consumer usage report, so choose and implement a source: Prometheus metrics (consumer-labelled counters) or a logger plugin (`http-logger` / `clickhouse-logger`) into a store the plugin queries. Record the choice and its accuracy limits in `spec/`.
- [ ] **R31 - Monthly quota semantics on APISIX** - `limit-count` uses a rolling time window, not calendar months. Decide how to align quotas with the monthly billing period (eg. scheduled counter reset, or Redis-backed counter keyed by month) and make the Discourse-displayed "remaining" figure match what the gateway enforces.
- [ ] **R32 - Secret handling on APISIX** - enable APISIX data encryption for credentials, confirm what the Admin API returns for stored keys, and decide whether "show credentials" is possible at all or keys are display-once.
- [ ] **R33 - Local APISIX development stack** - extend `apisix-docker-compose.yml` with a mock upstream, seed script for test consumer groups/routes, and a runbook equivalent to `docs/test-apim-runbook.md`.

## Usage metrics

- [ ] **R34 - Usage data model** - Rails models for usage per consumer, credential, product, and period (builds on R7-R9), populated by the provider adapter's usage fetch.
- [ ] **R35 - Quota and remaining-allowance calculation** - per consumer and per tier: used, limit, remaining, and projected end-of-month usage, from the same data the gateway enforces against.
- [ ] **R36 - User and team usage dashboard** - on the user and group APIM tabs, show current-month usage against quota, remaining allowance, history, and last-updated time. Group members see their team's shared usage.
- [ ] **R37 - Admin usage overview** - sortable, filterable table of all consumers with tier, usage, percentage of quota, and last activity; includes CSV export.
- [ ] **R38 - Data Explorer queries** - ship example Data Explorer queries for common questions (top consumers, consumers near quota, inactive keys).

## Notifications

- [ ] **R39 - Quota threshold notifications** - notify users (and group owners for team plans) when usage crosses configurable thresholds (eg. 75%, 90%, 100%) via Discourse notifications, and by email using Discourse's existing email preferences. Send each threshold at most once per period.
- [ ] **R40 - Monthly usage summary** - optional periodic digest (PM/email) of last month's usage and the new period's allowance. Until then, `s/monthly-usage-email.py` covers Azure ([docs/monthly-usage-email.md](docs/monthly-usage-email.md)); retire it when this ships.
- [ ] **R41 - Key lifecycle notifications** - notify owners when a key is created, rotated, scheduled to expire, revoked, or when their tier changes.
- [ ] **R42 - Notification settings** - site settings for thresholds and templates; user opt-out respects Discourse notification preferences; all copy in locale files.

## Credential management

- [ ] **R43 - Self-service key rotation** - users and group owners can rotate a key; the new key is issued alongside the old one for a configurable grace period before the old one is revoked. Uses multiple credentials per consumer on APISIX and primary/secondary keys on Azure.
- [ ] **R44 - Admin-forced rotation and revocation** - staff can rotate or revoke any key immediately (eg. leaked key), with an optional reason sent to the owner.
- [ ] **R45 - Key history** - keep a record of past credentials (fingerprint, created, rotated, revoked, by whom), never the raw secret, so old keys can still be attributed in usage history.
- [ ] **R46 - Key expiry** - optional maximum key age per tier with advance notice (R41) before expiry.

## Admin and team management

- [ ] **R47 - Key owner lookup** - staff can paste a key, key fingerprint, or gateway consumer/subscription ID and get the owning Discourse user or group, tier, and usage. Needed for support and incident response.
- [ ] **R48 - Tiers as Discourse groups** - admin maps each tier/plan to a Discourse group. Adding a user to the group provisions gateway access at that tier; removing them downgrades or revokes it. Driven by Discourse group membership events, with a periodic reconciliation job that reports and corrects drift.
- [ ] **R49 - List consumers by tier and usage band** - admin view and API to list users at a given tier and/or usage range (eg. "free tier, over 90% of quota", "paid tier, inactive 60 days").
- [ ] **R50 - Bulk contact** - from any R49 filter, message all matching users via Discourse group PM or email. Where possible, use the tier groups directly; for ad hoc filters, populate a temporary or automatic group and message that.
- [ ] **R51 - Tier change workflow** - admin upgrade/downgrade of a user or team between tiers, applied to the gateway and reflected in group membership, with owner notification.
- [ ] **R52 - Audit log** - record every access-affecting action (issue, rotate, revoke, tier change, bulk message) in Discourse's staff action log.
- [ ] **R53 - Admin permissions** - allow a designated "API managers" group, not only full admins, to use the admin features.

## Later

- [ ] **R54 - Additional open-source gateways** - assess Kong OSS, Tyk OSS, or Gravitee against the R20 interface once the APISIX adapter is stable.
- [ ] **R55 - Migration tooling** - move consumers, tiers, and history from an Azure instance to APISIX without users needing to re-register (new keys issued with notice, or keys imported where the gateway allows).
- [ ] **R56 - API catalogue pages** - per-product documentation pages (OpenAPI rendering) linked to Discourse categories for support discussion.
