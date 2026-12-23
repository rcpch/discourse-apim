import { module, test } from "qunit";
import { writeSample } from "discourse/plugins/discourse-apim/discourse/lib/samples";

const API = {
  base_url: "https://api.example.com/v1",
  key_header: "Subscription-Key",
};

const endpoint = (http_method, url_path, details = {}) => ({
  http_method,
  url_path,
  parameters: [],
  ...details,
});

const write = (language, details) =>
  writeSample(language, { api: API, parameters: {}, ...details });

module("Unit | lib | samples", function () {
  test("fills in parameters, and leaves gaps for the ones it doesn't know", function (assert) {
    const details = {
      endpoint: endpoint("GET", "/areas/{postcode}/{kind}", {
        parameters: [
          { name: "postcode", in: "path", required: true },
          { name: "kind", in: "path", required: true },
          { name: "year", in: "query", required: true },
          { name: "limit", in: "query" },
          { name: "X-Note", in: "header" },
        ],
      }),
      parameters: { postcode: "SW1A 1AA", year: 2019, "X-Note": "it's" },
    };

    assert.strictEqual(
      write("curl", details),
      [
        "curl 'https://api.example.com/v1/areas/SW1A%201AA/{kind}?year=2019' \\",
        "  --header 'Subscription-Key: YOUR_KEY' \\",
        "  --header 'X-Note: it'\\''s'",
      ].join("\n")
    );
  });

  test("includes the API's version, and the key if it's known", function (assert) {
    const code = write("curl", {
      api: {
        ...API,
        version_query: "api-version=2024-01",
        version_header: "X-Version: v2",
      },
      endpoint: endpoint("DELETE", "/things/1"),
      key: "abc123",
    });

    assert.strictEqual(
      code,
      [
        "curl 'https://api.example.com/v1/things/1?api-version=2024-01' \\",
        "  --request DELETE \\",
        "  --header 'Subscription-Key: abc123' \\",
        "  --header 'X-Version: v2'",
      ].join("\n")
    );
  });

  test("sends JSON in each language's own way", function (assert) {
    const details = {
      endpoint: endpoint("POST", "/people", {
        request_body: { content_type: "application/json" },
      }),
      body: { name: "O'Brien", adult: true, note: null, words: ["true"] },
    };
    const json = JSON.stringify(details.body, null, 2);

    assert.true(
      write("curl", details).endsWith(
        `--data '${json.replace("O'Brien", "O'\\''Brien")}'`
      )
    );
    assert.true(write("powershell", details).includes(`@'\n${json}\n'@`));
    assert.true(write("csharp", details).includes(`"name": "O'Brien"`));
    assert.true(
      write("javascript", details).includes("body: JSON.stringify({")
    );

    const python = write("python", details);
    assert.true(python.includes(`"adult": True,`));
    assert.true(python.includes(`"note": None,`));
    assert.true(python.includes(`"true",`), "text stays as text");
  });

  test("sends anything else as it is", function (assert) {
    const details = {
      endpoint: endpoint("PUT", "/xml", {
        request_body: { content_type: "text/xml" },
      }),
      body: "<a>1</a>",
    };

    assert.true(write("curl", details).endsWith("--data '<a>1</a>'"));
    assert.true(write("python", details).includes(`data="<a>1</a>"`));
    assert.true(
      write("javascript", details).includes(`"Content-Type": "text/xml"`)
    );
  });

  test("says when a request that could have a body doesn't", function (assert) {
    const details = { endpoint: endpoint("POST", "/start") };

    assert.true(write("curl", details).endsWith("--data ''"));
    assert.false(write("javascript", details).includes("body"));
  });
});
