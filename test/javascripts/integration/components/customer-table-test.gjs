import { fillIn, find, render, waitUntil } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DiscourseURL from "discourse/lib/url";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import ApimCustomerTable from "discourse/plugins/discourse-apim/discourse/components/apim/customer-table";

const ANSWER = ".apim-key-search";
const SEARCH = ".d-filter-controls input";
const NONE = [];
const KEYS = [
  { id: 1, customer: "Northshire Clinic", name: "Free", status: "never_used" },
];

module("Integration | Component | ApimCustomerTable", function (hooks) {
  setupRenderingTest(hooks, { stubRouter: true });

  test("doesn't leave the last key's answer up while looking for another", async function (assert) {
    sinon.stub(DiscourseURL, "replaceState");
    let answer;
    const held = new Promise((resolve) => (answer = resolve));
    const first = "a".repeat(32);

    pretender.post("/apim/dashboard/key-searches.json", ({ requestBody }) =>
      requestBody.includes(first)
        ? response({ status: "works", key_id: 1, customer: KEYS[0].customer })
        : held
    );
    await render(
      <template>
        <ApimCustomerTable @apis={{NONE}} @keys={{KEYS}} @plans={{NONE}} />
      </template>
    );
    await fillIn(SEARCH, first);

    assert
      .dom(ANSWER)
      .hasText("This key belongs to Northshire Clinic, and it works.");
    assert.dom("[data-key-id]").exists({ count: 1 }, "it's in the list");

    const searched = fillIn(SEARCH, "b".repeat(32));
    await waitUntil(() => find(ANSWER)?.textContent.startsWith("Looking"));

    assert.dom("[data-key-id]").doesNotExist("nor is it still in the list");

    answer(response({ status: "unknown", key_id: null, customer: null }));
    await searched;

    assert.dom(ANSWER).includesText("This isn't one of your service's keys.");
  });
});
