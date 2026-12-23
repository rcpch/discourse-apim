#!/usr/bin/env python3
"""Email API key owners a summary of last month's usage.

For services that can't use the plugin's own reports yet. It needs only Python 3 and does
not use Discourse or the plugin. Setup is in docs/monthly-usage-email.md. It stops working
on 15 March 2027, when Microsoft retires the reports it reads.

By default this is a dry run: it prints what it would send and sends nothing.

  s/monthly-usage-email.py --config usage-email.ini                     # preview
  s/monthly-usage-email.py --config usage-email.ini --missing-contacts  # CSV of keys to fill in
  s/monthly-usage-email.py --config usage-email.ini --test-to you@example.com
  s/monthly-usage-email.py --config usage-email.ini --send

It only reads from Azure. It authenticates as the VM's managed identity, or as your
`az login` when there isn't one.
"""

import argparse
import configparser
import csv
import json
import os
import smtplib
import ssl
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from collections import defaultdict
from datetime import datetime, timedelta, timezone
from email.message import EmailMessage
from email.utils import formatdate, make_msgid, parseaddr

API_VERSION = "2022-08-01"
METADATA_URL = (
    "http://169.254.169.254/metadata/identity/oauth2/token"
    "?api-version=2018-02-01&resource=https://management.azure.com/"
)
SKIP = "skip"

CONFIG_KEYS = {
    "azure": ["subscription_id", "resource_group", "service_name"],
    "usage": ["contacts", "sent_log", "internal_domains"],
    "mail": ["host", "port", "username", "password", "from", "reply_to", "summary_to"],
}


class UsageEmailError(Exception):
    pass


# Configuration


def load_config(path):
    parser = configparser.ConfigParser(interpolation=None)
    try:
        with open(os.path.expanduser(path), encoding="utf-8") as f:
            parser.read_file(f)
    except (OSError, configparser.Error) as e:
        raise UsageEmailError(f"Could not read config {path}: {e}")

    for section in parser.sections():
        if section not in CONFIG_KEYS:
            raise UsageEmailError(f"Unknown section [{section}] in {path}")
        for key in parser[section]:
            if key not in CONFIG_KEYS[section]:
                raise UsageEmailError(f"Unknown setting '{key}' in [{section}] of {path}")

    config = {
        section: {key: parser.get(section, key, fallback="").strip() for key in keys}
        for section, keys in CONFIG_KEYS.items()
    }
    require_settings(config, "azure")
    require_settings(config, "usage")
    return config


def require_settings(config, section):
    missing = [key for key in CONFIG_KEYS[section] if not config[section][key]]
    if missing:
        raise UsageEmailError(f"Missing settings in [{section}]: {', '.join(missing)}")
    if section == "mail" and not config["mail"]["port"].isdigit():
        raise UsageEmailError("port in [mail] must be a number, eg. 587")


def load_contacts(path):
    """Returns {subscription: [emails]}, where an empty list means deliberately skipped.

    Returns None if there is no file yet. An empty one counts as that, because
    `--missing-contacts >> contacts.csv` creates it before this script starts.
    """
    path = os.path.expanduser(path)
    if not os.path.exists(path) or os.path.getsize(path) == 0:
        return None
    contacts = {}
    # utf-8-sig because Excel adds a byte order mark when it saves a CSV
    with open(path, encoding="utf-8-sig", newline="") as f:
        reader = csv.DictReader(f)
        if not {"subscription", "email"} <= set(reader.fieldnames or []):
            raise UsageEmailError(f"{path} needs 'subscription' and 'email' columns")
        for row in reader:
            subscription = (row["subscription"] or "").strip()
            email = (row["email"] or "").strip().lower()
            if not subscription or not email:
                continue  # not filled in yet, so it stays on the missing list
            emails = contacts.setdefault(subscription, [])
            if email == SKIP:
                continue
            if "@" not in parseaddr(email)[1]:
                raise UsageEmailError(f"{path} line {reader.line_num}: '{email}' is not an email")
            if email not in emails:
                emails.append(email)
    return contacts


# Azure


def get_access_token():
    request = urllib.request.Request(METADATA_URL, headers={"Metadata": "true"})
    # The metadata service must not be reached through a proxy
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    try:
        with opener.open(request, timeout=3) as response:
            return json.load(response)["access_token"]
    except (OSError, ValueError, KeyError):
        pass  # not an Azure VM, or one without a managed identity

    command = ["az", "account", "get-access-token", "--resource", "https://management.azure.com/"]
    try:
        result = subprocess.run(command, capture_output=True, text=True, check=True)
        return json.loads(result.stdout)["accessToken"]
    except (OSError, subprocess.CalledProcessError, ValueError, KeyError):
        raise UsageEmailError(
            "Could not get an Azure access token from a managed identity or the Azure CLI. "
            "Off the VM, run `az login` first."
        )


class Apim:
    def __init__(self, azure, token):
        self.token = token
        self.base_url = (
            f"https://management.azure.com/subscriptions/{azure['subscription_id']}"
            f"/resourceGroups/{azure['resource_group']}"
            f"/providers/Microsoft.ApiManagement/service/{azure['service_name']}"
        )

    def list(self, path, **params):
        query = urllib.parse.urlencode({**params, "api-version": API_VERSION})
        url = f"{self.base_url}/{path}?{query}"
        items = []
        while url:
            page = self.get(url)
            items.extend(page["value"])
            url = page.get("nextLink")
        return items

    def get(self, url, attempts=4):
        request = urllib.request.Request(url, headers={"Authorization": f"Bearer {self.token}"})
        for attempt in range(1, attempts + 1):
            try:
                with urllib.request.urlopen(request, timeout=60) as response:
                    return json.load(response)
            except urllib.error.HTTPError as e:
                if attempt == attempts or (e.code != 429 and e.code < 500):
                    detail = e.read().decode("utf-8", "replace")[:500]
                    raise UsageEmailError(f"Azure returned {e.code} for {url}: {detail}")
            except OSError as e:
                if attempt == attempts:
                    raise UsageEmailError(f"Could not reach Azure: {e}")
            time.sleep(5 * attempt)

    def usage(self, month):
        end = next_month(month) - timedelta(days=1)
        rows = self.list(
            "reports/bySubscription",
            **{
                "$filter": f"timestamp ge datetime'{month}T00:00:00' "
                f"and timestamp le datetime'{end}T23:59:59'"
            },
        )
        usage = defaultdict(lambda: {"total": 0, "success": 0, "blocked": 0})
        for row in rows:
            counts = usage[last_segment(row["subscriptionId"])]
            counts["total"] += row["callCountTotal"]
            counts["success"] += row["callCountSuccess"]
            counts["blocked"] += row["callCountBlocked"]
        return usage


# Working out who gets what


def last_segment(resource_id):
    return (resource_id or "").rsplit("/", 1)[-1]


def next_month(month):
    return (month.replace(day=28) + timedelta(days=4)).replace(day=1)


def previous_month(month):
    return (month - timedelta(days=1)).replace(day=1)


def month_name(month):
    return month.strftime("%B %Y")


def scope_name(scope, products, apis):
    """A key is for a product (plan), a single API, or the whole service."""
    name = last_segment(scope).split(";")[0]
    if "/products/" in scope:
        return products.get(name) or name
    if "/apis/" in scope and name:
        return apis.get(name) or name
    return "All APIs"


def is_internal(email, internal_domains):
    domain = email.rsplit("@", 1)[-1]
    return any(domain == d or domain.endswith(f".{d}") for d in internal_domains)


def build_keys(apim, month):
    """Every key used during the month, with its owner and usage."""
    current = apim.usage(month)
    before = apim.usage(previous_month(month))
    users = {u["name"]: u["properties"] for u in apim.list("users", **{"$top": 1000})}
    subscriptions = {
        s["name"]: s["properties"] for s in apim.list("subscriptions", **{"$top": 1000})
    }
    products = {p["name"]: p["properties"]["displayName"] for p in apim.list("products")}
    apis = {a["name"]: a["properties"]["displayName"] for a in apim.list("apis")}

    keys = []
    for name, counts in current.items():
        if counts["total"] == 0:
            continue
        subscription = subscriptions.get(name, {})
        owner = users.get(last_segment(subscription.get("ownerId")), {})
        keys.append(
            {
                "subscription": name,
                "label": subscription.get("displayName") or "",
                "plan": scope_name(subscription.get("scope") or "", products, apis),
                "owner_email": (owner.get("email") or "").strip().lower(),
                "usage": counts,
                "previous": before[name],
            }
        )
    return sorted(keys, key=lambda k: (k["plan"], k["label"], k["subscription"]))


def assign_recipients(keys, contacts, internal_domains):
    """Returns ({email: [keys]}, [keys with nobody to email], [deliberately skipped keys]).

    The contacts file wins. Otherwise the key's owner in Azure is used, unless they are
    internal: staff own keys on customers' behalf, and keys the plugin creates for groups
    have placeholder addresses.
    """
    recipients, missing, skipped = defaultdict(list), [], []
    for key in keys:
        owner = key["owner_email"]
        if key["subscription"] in contacts:
            emails = contacts[key["subscription"]]
            if not emails:
                skipped.append(key)
        elif owner and not is_internal(owner, internal_domains):
            emails = [owner]
        else:
            emails = []
            missing.append(key)
        for email in emails:
            recipients[email].append(key)
    return dict(sorted(recipients.items())), missing, skipped


# Messages


def usage_body(keys, month, sender_name):
    previous = previous_month(month).strftime("%B")
    plans = [key["plan"] for key in keys]
    lines = ["Hello,", "", f"This is your API usage for {month_name(month)}.", ""]
    for key in keys:
        title = key["plan"]
        if plans.count(title) > 1 and key["label"]:
            title += f" - {key['label']}"
        usage = key["usage"]
        lines += [
            title,
            f"  Successful calls: {usage['success']:,} ({previous}: {key['previous']['success']:,})",
            f"  All calls: {usage['total']:,} ({previous}: {key['previous']['total']:,})",
        ]
        if usage["blocked"]:
            lines.append(
                f"  Blocked calls: {usage['blocked']:,} (usually an invalid key or a usage limit)"
            )
        lines.append("")
    lines += [
        "If this doesn't look right, or you would rather not get these emails, please reply "
        "and let us know.",
        "",
        sender_name,
    ]
    return "\n".join(lines) + "\n"


def summary_body(month, keys, recipients, missing, skipped, sent, already_sent, failed):
    lines = [
        f"API usage emails for {month_name(month)}",
        "",
        f"Keys used:            {len(keys)}",
        f"People to email:      {len(recipients)}",
        f"Sent this run:        {len(sent)}",
        f"Sent in earlier runs: {len(already_sent)}",
        f"Failed:               {len(failed)}",
        f"Keys skipped:         {len(skipped)}",
        f"Keys with no contact: {len(missing)}",
    ]
    if failed:
        lines += ["", "Failed (run again to retry only these):"]
        lines += [f"  {email}: {error}" for email, error in failed]
    if missing:
        lines += ["", "No contact, so nobody was emailed. Add these to the contacts file:"]
        lines += [
            f"  {key['subscription']}  {key['label']}  ({key['plan']}, "
            f"{key['usage']['total']:,} calls)"
            for key in missing
        ]
    return "\n".join(lines) + "\n"


def make_message(mail, to, subject, body):
    message = EmailMessage()
    message["From"] = mail["from"]
    message["To"] = to
    message["Reply-To"] = mail["reply_to"]
    message["Subject"] = subject
    message["Date"] = formatdate()
    message["Message-ID"] = make_msgid(domain=parseaddr(mail["from"])[1].rsplit("@", 1)[-1])
    message["Auto-Submitted"] = "auto-generated"
    message.set_content(body)
    return message


def send_message(mail, message):
    context = ssl.create_default_context()
    port = int(mail["port"])
    if port == 465:
        server = smtplib.SMTP_SSL(mail["host"], port, timeout=60, context=context)
    else:
        server = smtplib.SMTP(mail["host"], port, timeout=60)
    with server:
        if port != 465:
            server.starttls(context=context)
        server.login(mail["username"], mail["password"])
        server.send_message(message)


# The sent log stops a second run in the same month from emailing anyone twice


def load_sent(path, month):
    try:
        with open(os.path.expanduser(path), encoding="utf-8") as f:
            rows = [line.rstrip("\n").split("\t") for line in f]
    except FileNotFoundError:
        return set()
    return {row[1] for row in rows if len(row) == 2 and row[0] == f"{month:%Y-%m}"}


def record_sent(path, month, email):
    with open(os.path.expanduser(path), "a", encoding="utf-8") as f:
        f.write(f"{month:%Y-%m}\t{email}\n")


# Commands


def write_missing_contacts(missing, include_header, out):
    writer = csv.writer(out, lineterminator="\n")
    if include_header:
        writer.writerow(["subscription", "email", "note"])
    for key in missing:
        owner = key["owner_email"] or "no owner"
        writer.writerow([key["subscription"], "", f"{key['label']} | {key['plan']} | {owner}"])


def send_all(config, month, recipients, subject, sender_name, send=send_message):
    """Emails everyone not already in the sent log. Returns (sent, already sent, failed)."""
    sent_log = config["usage"]["sent_log"]
    # Fail before the first email, not after it, if the log can't be written
    with open(os.path.expanduser(sent_log), "a", encoding="utf-8"):
        pass
    logged = load_sent(sent_log, month)
    sent, already_sent, failed = [], [], []
    for email, keys in recipients.items():
        if email in logged:
            already_sent.append(email)
            continue
        body = usage_body(keys, month, sender_name)
        try:
            send(config["mail"], make_message(config["mail"], email, subject, body))
        except (OSError, smtplib.SMTPException, ValueError) as e:
            failed.append((email, str(e)))
            continue
        record_sent(sent_log, month, email)
        sent.append(email)
    return sent, already_sent, failed


def parse_month(value):
    try:
        return datetime.strptime(value, "%Y-%m").date()
    except ValueError:
        raise argparse.ArgumentTypeError("use YYYY-MM, eg. 2026-11")


def parse_args(argv):
    parser = argparse.ArgumentParser(
        description="Email API key owners last month's usage. Sends nothing without --send."
    )
    parser.add_argument("--config", required=True, help="path to the .ini config file")
    parser.add_argument("--month", type=parse_month, help="YYYY-MM (default: last month)")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--send", action="store_true", help="email everyone, then the summary")
    mode.add_argument(
        "--test-to", metavar="EMAIL", help="send one example and the summary to this address only"
    )
    mode.add_argument(
        "--missing-contacts", action="store_true", help="print used keys with no contact, as CSV"
    )
    return parser.parse_args(argv)


def run(args, config):
    this_month = datetime.now(timezone.utc).date().replace(day=1)
    month = args.month or previous_month(this_month)
    if month >= this_month:
        raise UsageEmailError(f"{month_name(month)} hasn't finished yet")

    contacts_path = config["usage"]["contacts"]
    contacts = load_contacts(contacts_path)
    if contacts is None:
        if args.send:
            raise UsageEmailError(f"Contacts file {contacts_path} is missing or empty")
        print(f"Note: {contacts_path} is missing or empty", file=sys.stderr)

    internal_domains = [
        d.strip().lower() for d in config["usage"]["internal_domains"].split(",") if d.strip()
    ]
    keys = build_keys(Apim(config["azure"], get_access_token()), month)
    recipients, missing, skipped = assign_recipients(keys, contacts or {}, internal_domains)

    if args.missing_contacts:
        write_missing_contacts(missing, contacts is None, sys.stdout)
        return 0

    mail = config["mail"]
    subject = f"Your API usage for {month_name(month)}"
    name, address = parseaddr(mail["from"])
    sender_name = name or address
    sent, already_sent, failed = [], [], []

    if args.send:
        sent, already_sent, failed = send_all(config, month, recipients, subject, sender_name)
    elif args.test_to:
        for example in list(recipients.values())[:1]:
            body = usage_body(example, month, sender_name)
            send_message(mail, make_message(mail, args.test_to, f"[TEST] {subject}", body))
    else:
        for email, owned in recipients.items():
            print(f"To: {email}\nSubject: {subject}\n\n{usage_body(owned, month, sender_name)}")
            print("-" * 72)

    summary = summary_body(
        month, keys, recipients, missing, skipped, sent, already_sent, failed
    )
    print(summary)
    if args.send or args.test_to:
        to = args.test_to or mail["summary_to"]
        prefix = "[TEST] " if args.test_to else ""
        summary_subject = f"{prefix}API usage emails: {month_name(month)} summary"
        send_message(mail, make_message(mail, to, summary_subject, summary))
    else:
        print("Dry run: nothing was sent.")
    return 1 if failed else 0


def main(argv=None):
    args = parse_args(argv)
    config = None
    try:
        config = load_config(args.config)
        if args.send or args.test_to:
            require_settings(config, "mail")
        return run(args, config)
    except (UsageEmailError, OSError, smtplib.SMTPException) as e:
        print(f"Error: {e}", file=sys.stderr)
        if args.send and config and config["mail"]["summary_to"]:
            mail = config["mail"]
            try:
                body = f"The monthly API usage email run stopped with an error:\n\n{e}\n"
                subject = "API usage emails: run FAILED"
                send_message(mail, make_message(mail, mail["summary_to"], subject, body))
            except (OSError, smtplib.SMTPException, ValueError) as mail_error:
                print(f"Error: could not email the failure either: {mail_error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
