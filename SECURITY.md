# Security

This plugin handles API keys and customers' details, so please report problems privately.

## Reporting a problem

Use [GitHub's private form](https://github.com/rcpch/discourse-apim/security/advisories/new). Don't open an issue, or post about it on a forum.

Say what could happen, how to make it happen, and which commit you're using. Leave out real keys and anything about real people. If it could affect patients' care, say so first.

We'll reply there. Once there's a fix, we'll publish an advisory, and credit you if you'd like.

## Which versions get fixes

- `live`, which is what forums on the newest Discourse install.
- The newest `d-compat/` branch, for forums that stay on a Discourse release.

To get a fix, rebuild your forum or update the plugin at `/admin/update`.

## Problems somewhere else

Report problems in Discourse [to Discourse](https://github.com/discourse/discourse/security/policy), and problems in Azure API Management [to Microsoft](https://msrc.microsoft.com/report).

If one of your keys has leaked, [replace it](docs/how-it-works.md#replacing-a-key). You don't need to tell us.
