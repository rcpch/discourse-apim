# Agent Instructions

This plugin turns a Discourse forum into a developer portal for Azure API Management. People get their API keys and see their usage, and the team that runs the service sees every customer. It's for anyone with APIs on Azure API Management, not one organisation.

This file is the entry point for AI coding agents. Read it before changing anything.

## Read first

Before any work on the plugin, read these in order:

1. [`discourse-plugins.md`](https://github.com/pacharanero/house-style/blob/main/discourse-plugins.md) in house-style: when to build a plugin, and how to test and install one.
2. [`AI-AGENTS.md`](https://github.com/discourse/discourse/blob/main/AI-AGENTS.md) in Discourse: its own rules, including those for plugins.
3. The [skills in Discourse](https://github.com/discourse/discourse/tree/main/.skills) that match the task, as `AI-AGENTS.md` directs.

**Where Discourse's instructions conflict with house-style, follow Discourse's.** Some of the older code here doesn't follow them yet, so go by the instructions rather than copying what's nearby.

On Marcus's machines, house-style is in `~/code/house-style` and Discourse is in `~/code/discourse/discourse`, with this plugin linked into its `plugins` folder.

Then read what's particular to this plugin:

- [README.md](README.md): what it does, and its settings.
- [docs/how-it-works.md](docs/how-it-works.md): the rules it follows, such as who can see what. If you change a rule, change it there too.
- [docs/development.md](docs/development.md): setting up, where things are, and [things to keep to](docs/development.md#things-to-keep-to).
- [SAFETY.md](SAFETY.md): how a mistake here could affect patients. If you change something it mentions, change it there too.
- [roadmap.md](roadmap.md): what's planned. Codes such as `R12` [never change](https://github.com/pacharanero/house-style/blob/main/specs.md#stable-roadmap-item-codes).

## What must stay true

- Never store, log or email an API key, give one to an AI assistant, or show one to anybody who [isn't allowed to see it](docs/how-it-works.md#who-can-do-what).
- Only Azure blocks calls. Limits set in the plugin are for guidance, because cutting off a live system could do harm.
- Usage reports and alerts stay off until a site's admins turn them on.
- The code, wording and docs suit any organisation and any API.
- This repository is public. Keep real customers' names, email addresses, usage and keys out of it, including tests, pictures and commit messages. Make names up instead.
- Never edit a migration that's already in `live`. Add another.

## Decisions

- It's a plugin, not a theme component, because it keeps Azure credentials on the server, stores usage, runs jobs and checks who can see each key.
- The dashboard is at `/apim`, not under `/admin/plugins`, because sites can open it to groups who aren't admins.
- The GitHub workflows are the ones in Discourse's plugin skeleton, which call its shared ones by version tag, not by commit SHA as house-style asks. They follow changes to Discourse that way. They run on `live` instead of `main`.
- The linters' versions follow Discourse's plugin skeleton, so there's no Dependabot. To update them, run `pnpm update-skeleton`, look through what it changed, then run the checks below. Nothing in `package.json` or the `Gemfile` reaches a forum.

## Before every commit

```bash
s/test
s/test-js
s/lint
```

These run in Discourse's development container, and never contact Azure.

A development site might be connected to a real service, though. Looking around it is safe, but getting, giving, replacing, suspending or moving a key there affects real customers. For anything that writes, use [a test service](docs/test-apim-runbook.md).

If a change affects who can see or use something, test it as a visitor, a member, someone in the key's group, and staff. When you fix a bug, [look for the same mistake elsewhere](https://github.com/pacharanero/house-style/blob/main/agents.md#fix-the-class-not-just-the-instance).

## Git

- Treat `live` as production. Forums install whatever is on it each time they rebuild or update.
- Work on a branch, and commit each finished piece of work there. Only push when you're asked to.
- Start commit messages with [Discourse's prefixes](https://github.com/discourse/discourse/blob/main/.skills/discourse-pr/SKILL.md), such as `FEATURE:` or `FIX:`. Older ones here have `feat:` or `fix:`.
- Leave out [tool attribution](https://github.com/pacharanero/house-style/blob/main/commits.md#no-tool-attribution).

## Ask first

Get the maintainer's approval before you:

- push, open a pull request or deploy
- change anything on a live forum or in Azure, including settings
- do anything that sends an email, message or notification to someone

## Publicity

- Owner: Royal College of Paediatrics and Child Health
- Channels: [forum.rcpch.tech](https://forum.rcpch.tech), and others as RCPCH decides

When something worth sharing lands, [suggest a post](https://github.com/pacharanero/house-style/blob/main/publicity.md). Never publish one without approval.
