# Monthly usage emails without the plugin

`s/monthly-usage-email.py` emails each API key owner a summary of last month's usage. It's for services that want to start before they can use the plugin's own reports. It needs only Python 3, and only reads from Azure.

> [!IMPORTANT]
> Stop using it when you turn on the plugin's reports, or people will get both. It stops working on 15 March 2027 anyway, when Microsoft [retires the reports it reads](https://learn.microsoft.com/en-us/azure/api-management/breaking-changes/analytics-dashboard-retirement-march-2027). The plugin reads the logs instead, so it isn't affected.

Nothing is sent unless you pass `--send` or `--test-to`.

## Who gets an email

Each person gets one email covering all their keys that were used that month. For each key, the script picks the recipient in this order:

1. The contacts file, if the key is listed there.
2. The key's owner in Azure, unless their address is internal.
3. Nobody. The key is listed in the summary as having no contact.

Internal owners are ignored because staff often own keys on customers' behalf, and keys the plugin creates for groups have placeholder addresses.

## Setup

These steps are for an Azure virtual machine whose managed identity can read from API Management, such as the one your forum is on. The files hold customer addresses and a mail password, so keep them out of any repository.

1. Copy the script and create a private directory for its files:

   ```bash
   sudo install -m 755 s/monthly-usage-email.py /usr/local/bin/monthly-usage-email
   sudo install -d -m 700 /etc/usage-email
   ```

2. Create `/etc/usage-email/config.ini`. The mail settings can be the ones Discourse uses, from `/var/discourse/containers/app.yml`:

   ```ini
   [azure]
   subscription_id = <Azure subscription ID>
   resource_group = <resource group>
   service_name = <service name>

   [usage]
   contacts = /etc/usage-email/contacts.csv
   sent_log = /etc/usage-email/sent.log
   internal_domains = example.com

   [mail]
   host = smtp.example.com
   port = 587
   username = ...
   password = ...
   from = Example APIs <apis@example.com>
   reply_to = someone-who-reads-it@example.com
   summary_to = someone-who-reads-it@example.com
   ```

   `internal_domains` is comma-separated and includes subdomains. The mail server must support TLS (port 587 or 465).

3. List the keys that need a contact:

   ```bash
   sudo sh -c 'monthly-usage-email --config /etc/usage-email/config.ini --missing-contacts >> /etc/usage-email/contacts.csv'
   ```

   Fill in the `email` column. Put `skip` for keys nobody should be emailed about, such as our own. To email several people about one key, add a row for each. The `note` column is only there to help you identify the key.

   Use `>>`, not `>`, which would erase the contacts you have already filled in.

4. Preview every email:

   ```bash
   sudo monthly-usage-email --config /etc/usage-email/config.ini | less
   ```

5. Send one real example and the summary to yourself:

   ```bash
   sudo monthly-usage-email --config /etc/usage-email/config.ini --test-to you@example.com
   ```

6. Schedule it for 09:00 on the 1st of each month, in `/etc/cron.d/monthly-usage-email`:

   ```
   0 9 1 * * root /usr/local/bin/monthly-usage-email --config /etc/usage-email/config.ini --send >/dev/null
   ```

## Each month

`summary_to` gets an email with how many were sent, any that failed, and any keys with no contact. If the run stops with an error, it gets that instead. If no email arrives at all, the job did not run.

For new keys with no contact, repeat step 3, fill in the new rows, and run with `--send` again. Everyone already emailed for that month is skipped, so rerunning is safe. Use `--month 2026-11` for an earlier month.

If someone asks not to be emailed, add their keys to the contacts file with `skip`.
