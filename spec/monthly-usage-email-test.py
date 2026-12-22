"""Tests for s/monthly-usage-email.py. Needs no Azure or mail access.

Run with: python3 spec/monthly-usage-email-test.py
"""

import contextlib
import importlib.util
import io
import os
import tempfile
import unittest
from datetime import date
from unittest import mock

SCRIPT = os.path.join(os.path.dirname(__file__), "..", "s", "monthly-usage-email.py")
spec = importlib.util.spec_from_file_location("monthly_usage_email", SCRIPT)
script = importlib.util.module_from_spec(spec)
spec.loader.exec_module(script)

NOVEMBER = date(2026, 11, 1)
INTERNAL = ["rcpch.ac.uk"]
SERVICE = "/subscriptions/0/resourceGroups/rg/providers/Microsoft.ApiManagement/service/test"

CONFIG = """
[azure]
subscription_id = 0
resource_group = rg
service_name = test

[usage]
contacts = {dir}/contacts.csv
sent_log = {dir}/sent.log
internal_domains = rcpch.ac.uk

[mail]
host = smtp.example.com
port = 587
username = user
password = 100%secret
from = RCPCH APIs <apis@example.com>
reply_to = help@example.com
summary_to = team@example.com
"""


def counts(success, blocked=0):
    return {"total": success + blocked, "success": success, "blocked": blocked}


def key(subscription, owner_email="", plan="Free", label="", usage=None):
    return {
        "subscription": subscription,
        "label": label,
        "plan": plan,
        "owner_email": owner_email,
        "usage": usage or counts(10),
        "previous": counts(5),
    }


class FakeApim:
    def __init__(self, *_):
        pass

    def usage(self, month):
        usage = script.defaultdict(lambda: counts(0))
        if month == NOVEMBER:
            usage.update({"alice-key": counts(182, 3), "staff-key": counts(900), "idle": counts(0)})
        else:
            usage.update({"alice-key": counts(140)})
        return usage

    def list(self, path, **_):
        def item(name, **properties):
            return {"name": name, "properties": properties}

        return {
            "users": [
                item("alice", email="Alice@example.org"),
                item("staff", email="someone@rcpch.ac.uk"),
            ],
            "subscriptions": [
                item(
                    "alice-key",
                    displayName="mine",
                    ownerId=f"{SERVICE}/users/alice",
                    scope=f"{SERVICE}/products/free",
                ),
                item(
                    "staff-key",
                    displayName="Acme",
                    ownerId=f"{SERVICE}/users/staff",
                    scope=f"{SERVICE}/apis/growth",
                ),
            ],
            "products": [item("free", displayName="Free Tier (250 requests per month)")],
            "apis": [item("growth", displayName="Growth Charts API")],
        }[path]


class DateTest(unittest.TestCase):
    def test_month_boundaries(self):
        self.assertEqual(script.previous_month(date(2026, 1, 1)), date(2025, 12, 1))
        self.assertEqual(script.next_month(date(2026, 12, 1)), date(2027, 1, 1))
        self.assertEqual(script.next_month(date(2026, 1, 1)), date(2026, 2, 1))


class RecipientTest(unittest.TestCase):
    def assign(self, keys, contacts=None):
        return script.assign_recipients(keys, contacts or {}, INTERNAL)

    def test_one_email_per_person_covering_all_their_keys(self):
        recipients, missing, _ = self.assign([key("a", "x@example.org"), key("b", "x@example.org")])
        self.assertEqual(list(recipients), ["x@example.org"])
        self.assertEqual(len(recipients["x@example.org"]), 2)
        self.assertEqual(missing, [])

    def test_staff_placeholder_and_ownerless_keys_need_a_contact(self):
        keys = [
            key("a", "someone@rcpch.ac.uk"),
            key("b", "acme@discourse-group-placeholders.rcpch.ac.uk"),
            key("c", ""),
        ]
        recipients, missing, _ = self.assign(keys)
        self.assertEqual(recipients, {})
        self.assertEqual(missing, keys)

    def test_a_lookalike_domain_is_not_internal(self):
        self.assertFalse(script.is_internal("x@notrcpch.ac.uk", INTERNAL))

    def test_the_contacts_file_overrides_the_owner(self):
        recipients, _, _ = self.assign([key("a", "old@example.org")], {"a": ["new@example.org"]})
        self.assertEqual(list(recipients), ["new@example.org"])

    def test_skipped_keys_are_neither_emailed_nor_reported_missing(self):
        recipients, missing, skipped = self.assign([key("a", "x@example.org")], {"a": []})
        self.assertEqual((recipients, missing, len(skipped)), ({}, [], 1))


class ScopeTest(unittest.TestCase):
    def test_products_apis_and_whole_service(self):
        products, apis = {"free": "Free Tier"}, {"growth": "Growth Charts API"}
        for scope, expected in [
            (f"{SERVICE}/products/free", "Free Tier"),
            (f"{SERVICE}/apis/growth", "Growth Charts API"),
            (f"{SERVICE}/apis/growth;rev=2", "Growth Charts API"),
            (f"{SERVICE}/", "All APIs"),
            (f"{SERVICE}/apis/", "All APIs"),
        ]:
            self.assertEqual(script.scope_name(scope, products, apis), expected, scope)


class MessageTest(unittest.TestCase):
    def test_key_names_only_appear_when_needed_to_tell_keys_apart(self):
        one = script.usage_body([key("a", label="internal note")], NOVEMBER, "RCPCH")
        self.assertNotIn("internal note", one)
        two = [key("a", label="first"), key("b", label="second")]
        self.assertIn("Free - second", script.usage_body(two, NOVEMBER, "RCPCH"))


class CommandTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.dir = temp.name
        self.config = self.write("config.ini", CONFIG.format(dir=self.dir))
        self.write("contacts.csv", "subscription,email,note\nstaff-key,,Acme\n")

        self.outbox = []
        for name, value in {
            "Apim": FakeApim,
            "get_access_token": lambda: "token",
            "send_message": lambda _mail, message: self.outbox.append(message),
        }.items():
            patcher = mock.patch.object(script, name, value)
            patcher.start()
            self.addCleanup(patcher.stop)
        # send_all binds its default when defined, so point that at the outbox too
        patcher = mock.patch.object(
            script.send_all, "__defaults__", (lambda _mail, message: self.outbox.append(message),)
        )
        patcher.start()
        self.addCleanup(patcher.stop)

    def write(self, name, content):
        path = os.path.join(self.dir, name)
        with open(path, "w", encoding="utf-8") as f:
            f.write(content)
        return path

    def run_script(self, *args):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = script.main(["--config", self.config, "--month", "2026-11", *args])
        return code, out.getvalue(), err.getvalue()

    def sent_to(self):
        return [message["To"] for message in self.outbox]

    def test_sends_nothing_by_default(self):
        code, out, _ = self.run_script()
        self.assertEqual((code, self.outbox), (0, []))
        self.assertIn("To: alice@example.org", out)
        self.assertIn("Successful calls: 182 (October: 140)", out)
        self.assertIn("Blocked calls: 3", out)

    def test_send_emails_owners_then_the_summary(self):
        code, _, _ = self.run_script("--send")
        self.assertEqual(code, 0)
        self.assertEqual(self.sent_to(), ["alice@example.org", "team@example.com"])
        self.assertIn("staff-key", self.outbox[-1].get_content())

    def test_a_second_run_does_not_email_anyone_twice(self):
        self.run_script("--send")
        self.outbox.clear()
        self.run_script("--send")
        self.assertEqual(self.sent_to(), ["team@example.com"])

    def test_test_to_never_reaches_owners_or_the_sent_log(self):
        self.run_script("--test-to", "me@example.com")
        self.assertEqual(self.sent_to(), ["me@example.com", "me@example.com"])
        self.assertFalse(os.path.exists(os.path.join(self.dir, "sent.log")))

    def test_missing_contacts_output_can_be_filled_in_and_used(self):
        self.write("contacts.csv", "")  # as created by `--missing-contacts >> contacts.csv`
        _, out, _ = self.run_script("--missing-contacts")
        self.assertIn("staff-key,,Acme | Growth Charts API | someone@rcpch.ac.uk", out)
        self.write("contacts.csv", out.replace("staff-key,,", "staff-key,acme@example.net,"))
        self.run_script("--send")
        self.assertIn("acme@example.net", self.sent_to())

    def test_refuses_to_send_without_a_contacts_file(self):
        os.remove(os.path.join(self.dir, "contacts.csv"))
        code, _, err = self.run_script("--send")
        self.assertEqual((code, self.sent_to()), (1, ["team@example.com"]))
        self.assertIn("missing or empty", err)

    def test_a_failure_is_reported_and_retried_next_time(self):
        broken = mock.Mock(side_effect=OSError("mailbox on fire"))
        with mock.patch.object(script.send_all, "__defaults__", (broken,)):
            code, out, _ = self.run_script("--send")
        self.assertEqual(code, 1)
        self.assertIn("alice@example.org: mailbox on fire", out)
        self.outbox.clear()
        self.run_script("--send")
        self.assertIn("alice@example.org", self.sent_to())

    def test_a_run_that_cannot_reach_azure_emails_the_team(self):
        error = script.UsageEmailError("Azure is down")
        with mock.patch.object(script, "get_access_token", side_effect=error):
            code, _, _ = self.run_script("--send")
        self.assertEqual((code, self.sent_to()), (1, ["team@example.com"]))
        self.assertIn("FAILED", self.outbox[0]["Subject"])

    def test_refuses_a_month_that_has_not_finished(self):
        code, _, err = self.run_script("--month", "2999-01")
        self.assertEqual(code, 1)
        self.assertIn("hasn't finished", err)

    def test_rejects_unknown_settings_and_bad_contacts(self):
        self.write("contacts.csv", "subscription,email\nstaff-key,not-an-email\n")
        self.assertIn("not an email", self.run_script()[2])
        self.write("config.ini", CONFIG.format(dir=self.dir) + "sumary_to = typo@example.com\n")
        self.assertIn("Unknown setting 'sumary_to'", self.run_script()[2])


if __name__ == "__main__":
    unittest.main()
