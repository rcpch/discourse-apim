import { module, test } from "qunit";
import {
  formatDates,
  formatMonth,
  formatSeconds,
  joinList,
  joinSentences,
  mailtoLink,
  needsOwner,
  percentWorked,
  whoAndWhat,
  wrapAddress,
} from "discourse/plugins/discourse-apim/discourse/lib/apim";

module("Unit | lib | apim", function () {
  test("writes email links that every email program can read", function (assert) {
    assert.strictEqual(
      mailtoLink("jane+api@example.org"),
      "mailto:jane%2Bapi@example.org"
    );
    assert.strictEqual(
      mailtoLink("jane@example.org", {
        title: "Calls & limits",
        body: "Hello,\n\n100% used",
      }),
      "mailto:jane@example.org?subject=Calls%20%26%20limits&body=Hello%2C%0D%0A%0D%0A100%25%20used"
    );
  });

  test("names months in UTC, wherever someone is", function (assert) {
    assert.strictEqual(
      formatMonth("2026-12-01", { year: "numeric" }),
      "December 2026"
    );
  });

  test("says a range of dates without repeating what's the same", function (assert) {
    assert.strictEqual(
      formatDates("2026-02-15", "2026-02-15"),
      "February 15, 2026"
    );
    assert.strictEqual(
      formatDates("2026-02-15", "2026-02-19").replace(/\s*–\s*/, "-"),
      "February 15-19, 2026"
    );
  });

  test("gives times in seconds, but never as none at all", function (assert) {
    assert.strictEqual(formatSeconds(1234), "1.23 seconds");
    assert.strictEqual(formatSeconds(1001), "1 second");
    assert.strictEqual(formatSeconds(2), "0.01 seconds");
  });

  test("says where a customer's from, unless that's what they're called", function (assert) {
    const key = { customer: "Jane Smith", name: "Free" };
    assert.strictEqual(whoAndWhat(key), "Free");
    assert.strictEqual(
      whoAndWhat({ ...key, name_from_team: "Eastvale Clinic" }),
      "Eastvale Clinic, Free"
    );
    assert.strictEqual(
      whoAndWhat({
        ...key,
        name_from_team: "Eastvale Clinic",
        organisation: "Eastvale NHS Trust",
      }),
      "Eastvale NHS Trust, Free"
    );
    assert.strictEqual(
      whoAndWhat({
        ...key,
        customer: "Eastvale Clinic",
        name_from_team: "Eastvale Clinic",
      }),
      "Free"
    );
  });

  test("puts pieces together without the empty ones", function (assert) {
    assert.strictEqual(
      joinList("one", null, "two", "", "three"),
      "one, two, three"
    );
    assert.strictEqual(joinSentences("One.", undefined, "Two."), "One. Two.");
    assert.strictEqual(joinSentences(null), "");
  });

  test("never says every call worked if any didn't", function (assert) {
    assert.strictEqual(percentWorked(0, 5000), "100");
    assert.strictEqual(percentWorked(1, 1000000), "99.99");
    assert.strictEqual(percentWorked(5000, 5000), "0");
  });

  test("wraps email addresses without trusting what's in them", function (assert) {
    assert.strictEqual(
      wrapAddress("<b>jane</b>@example.org").toString(),
      "&lt;b&gt;jane&lt;/b&gt;@<wbr>example.org"
    );
    assert.strictEqual(wrapAddress("Smith & Co").toString(), "Smith &amp; Co");
  });

  test("knows when a customer can't see their key yet", function (assert) {
    const invited = { email: "jane@example.org", at: "2026-12-01" };

    assert.true(needsOwner({ status: "working" }));
    assert.true(needsOwner({ status: "working", owner: { only_team: true } }));

    assert.false(
      needsOwner({ status: "working", owner: { only_team: false } }),
      "they can see it"
    );
    assert.false(
      needsOwner({ status: "working", invited }),
      "they've been invited"
    );
    assert.false(
      needsOwner({ status: "suspended" }),
      "it doesn't work, so they don't need to"
    );
    assert.false(
      needsOwner({ status: "working", arrangement: "ours" }),
      "it isn't a customer's"
    );
  });
});
