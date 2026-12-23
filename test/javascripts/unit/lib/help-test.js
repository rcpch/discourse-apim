import { module, test } from "qunit";
import { describeKey } from "discourse/plugins/discourse-apim/discourse/lib/help";

const API_KEY = {
  name: "Free",
  reference: "free-jane",
  status: "failing",
  calls: 1204,
  rejected: 312,
  last_called_at: "2026-12-22T14:05:42.499Z",
  problems: [
    {
      title: "Values not accepted",
      code: 422,
      endpoint: "POST /calculate",
      api: "Growth",
      calls: 245,
    },
    { title: "Stopped waiting", code: null, api: "Growth", calls: 1 },
  ],
};

module("Unit | lib | help", function () {
  test("says what the team will need to know", function (assert) {
    const owner = { title: "Northshire", is_group: true };

    assert.strictEqual(
      describeKey(API_KEY, { owner, usageKnown: true }),
      `**About my key**

* Plan: Free
* Reference: free-jane
* Group: Northshire
* Status: Many calls rejected
* Last 30 days: 1,204 calls, 312 rejected
* Last call: December 22, 2026, 14:05 UTC

**What went wrong**

* 422 Values not accepted: \`POST /calculate\`, 245 calls
* Stopped waiting: Growth, 1 call

**What I need help with**

`
    );
  });

  test("leaves out what isn't known", function (assert) {
    const apiKey = {
      ...API_KEY,
      status: "unknown",
      last_called_at: null,
      problems: [],
    };
    const text = describeKey(apiKey, { owner: {}, usageKnown: false });

    assert.false(text.includes("30 days"));
    assert.false(text.includes("Last call"));
    assert.false(text.includes("What went wrong"));
  });
});
