import { module, test } from "qunit";
import {
  formatMonth,
  mailtoLink,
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

  test("wraps email addresses without trusting what's in them", function (assert) {
    assert.strictEqual(
      wrapAddress("<b>jane</b>@example.org").toString(),
      "&lt;b&gt;jane&lt;/b&gt;@<wbr>example.org"
    );
    assert.strictEqual(wrapAddress("Smith & Co").toString(), "Smith &amp; Co");
  });
});
