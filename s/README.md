# Scripts

| Script | What it does |
| --- | --- |
| `s/test` | Runs the Ruby and browser tests in Discourse's dev container. Give it a path to run just some, such as `s/test plugins/discourse-apim/spec/services`. |
| `s/test-js` | Runs the JavaScript unit tests, in the same container. |
| `s/lint` | Checks the code with Discourse's own linters, in the same container. `s/lint --fix` fixes what it can. |
| `s/azure-smoke-test.rb` | Checks the site can make every kind of read the plugin does in Azure. Changes nothing. See [Setting up Azure](../docs/azure-setup.md#3-check-it-works). |
| `s/find-posted-keys.rb` | Lists old posts, messages and chats that have a working API key in them, without showing the key. Changes nothing. |
| `s/check-azure-user-ids.rb` | Lists people and groups whose Azure user might not be theirs. Changes nothing. For sites that used the plugin before December 2026. |
| `s/monthly-usage-email.py` | Emails usage reports without the plugin. See [Monthly usage emails](../docs/monthly-usage-email.md). |
| `s/apisix` | Runs an Apache APISIX gateway locally, for trying it out. The plugin doesn't use it. |

The first three expect the container to be called `discourse_dev`. If yours isn't, set `DISCOURSE_DEV_CONTAINER`.
