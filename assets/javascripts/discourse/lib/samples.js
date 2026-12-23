// The same request in each language, ready to run once it has a key in it

export const KEY_PLACEHOLDER = "YOUR_KEY";

const lines = (...parts) => parts.flat().filter(isUsed).join("\n");
const isUsed = (line) => typeof line === "string";
const indent = (text, spaces) =>
  text.replaceAll("\n", `\n${" ".repeat(spaces)}`);
const capitalize = (method) => method[0] + method.slice(1).toLowerCase();
const takesBody = (method) => ["POST", "PUT", "PATCH"].includes(method);
const isType = ([name]) => name.toLowerCase() === "content-type";

// JSON's strings are also valid in every language here that uses double quotes
const quoted = (value) => JSON.stringify(value);
const json = (value) => JSON.stringify(value, null, 2);

function python(value) {
  const list = (open, close, items) =>
    items.length
      ? `${open}\n    ${items.map((item) => indent(item, 4)).join(",\n    ")},\n${close}`
      : open + close;

  if (Array.isArray(value)) {
    return list("[", "]", value.map(python));
  }

  if (value && typeof value === "object") {
    return list(
      "{",
      "}",
      Object.entries(value).map(
        ([name, item]) => `${quoted(name)}: ${python(item)}`
      )
    );
  }

  if (value === null) {
    return "None";
  }

  return typeof value === "boolean"
    ? value
      ? "True"
      : "False"
    : quoted(value);
}

const LANGUAGES = {
  curl({ method, url, headers, body, text }) {
    const quote = (value) => `'${value.replaceAll("'", "'\\''")}'`;
    // Otherwise it leaves out the length, which Azure insists on
    const data = body === undefined && takesBody(method) ? "" : text;
    const usual = data === undefined ? "GET" : "POST";

    return [
      `curl ${quote(url)}`,
      method === "HEAD" ? "--head" : method !== usual && `--request ${method}`,
      ...headers.map((header) => `--header ${quote(header.join(": "))}`),
      data !== undefined && `--data ${quote(data)}`,
    ]
      .filter(isUsed)
      .join(" \\\n  ");
  },

  powershell({ method, url, headers, body, text }) {
    const quote = (value) => `'${value.replaceAll("'", "''")}'`;
    const others = headers.filter((header) => !isType(header));
    const type = headers.find(isType);

    return lines(
      "$request = @{",
      `  Method = ${quote(capitalize(method))}`,
      `  Uri = ${quote(url)}`,
      others.length && [
        "  Headers = @{",
        ...others.map((header) => `    ${header.map(quote).join(" = ")}`),
        "  }",
      ],
      type && `  ContentType = ${quote(type[1])}`,
      body !== undefined && ["  Body = @'", text, "'@"],
      "}",
      "",
      "Invoke-RestMethod @request | ConvertTo-Json -Depth 20"
    );
  },

  csharp({ method, url, headers, body, text }) {
    const others = headers.filter((header) => !isType(header));
    const type = headers.find(isType)?.[1];

    return lines(
      body !== undefined && ["using System.Text;", ""],
      "using var client = new HttpClient();",
      "using var request = new HttpRequestMessage(",
      `    HttpMethod.${capitalize(method)},`,
      `    ${quoted(url)});`,
      ...others.map(
        (header) => `request.Headers.Add(${header.map(quoted).join(", ")});`
      ),
      body !== undefined && [
        "request.Content = new StringContent(",
        '    """',
        `    ${indent(text, 4)}`,
        '    """,',
        "    Encoding.UTF8,",
        `    ${quoted(type)});`,
      ],
      "",
      "using var response = await client.SendAsync(request);",
      "Console.WriteLine((int)response.StatusCode);",
      "Console.WriteLine(await response.Content.ReadAsStringAsync());"
    );
  },

  python({ method, url, headers, body, text, isJson }) {
    // It adds the right content type for JSON by itself
    const needed = headers.filter((header) => !isJson || !isType(header));

    return lines(
      "import requests",
      "",
      `response = requests.${method.toLowerCase()}(`,
      `    ${quoted(url)},`,
      needed.length &&
        `    headers=${indent(python(Object.fromEntries(needed)), 4)},`,
      body !== undefined &&
        (isJson
          ? `    json=${indent(python(body), 4)},`
          : `    data=${quoted(text)},`),
      ")",
      "print(response.status_code)",
      "print(response.text)"
    );
  },

  javascript({ method, url, headers, body, text, isJson }) {
    return lines(
      `const response = await fetch(${quoted(url)}, {`,
      method !== "GET" && `  method: ${quoted(method)},`,
      headers.length &&
        `  headers: ${indent(json(Object.fromEntries(headers)), 2)},`,
      body !== undefined &&
        (isJson
          ? `  body: JSON.stringify(${indent(json(body), 2)}),`
          : `  body: ${quoted(text)},`),
      "});",
      "",
      "console.log(response.status);",
      "console.log(await response.text());"
    );
  },
};

export const LANGUAGE_NAMES = [
  { id: "curl", name: "curl", highlight: "bash" },
  { id: "powershell", name: "PowerShell", highlight: "powershell" },
  { id: "csharp", name: "C#", highlight: "csharp" },
  { id: "python", name: "Python", highlight: "python" },
  { id: "javascript", name: "JavaScript", highlight: "javascript" },
];

// Values that aren't filled in are left as the {name} they have in the address
function buildRequest({ api, endpoint, parameters, body, key }) {
  const headers = [];
  const query = api.version_query ? [api.version_query] : [];
  let { url_path: path } = endpoint;

  if (api.key_header) {
    headers.push([api.key_header, key ?? KEY_PLACEHOLDER]);
  }

  if (api.version_header) {
    headers.push(api.version_header.split(": "));
  }

  endpoint.parameters.forEach(({ name, in: place, required }) => {
    const value = parameters[name] ?? "";
    const missing = value === "";

    if (missing && !required) {
      return;
    }

    const encoded = missing ? `{${name}}` : encodeURIComponent(value);

    if (place === "path") {
      path = path.replace(`{${name}}`, () => encoded);
    } else if (place === "query") {
      query.push(`${encodeURIComponent(name)}=${encoded}`);
    } else {
      headers.push([name, missing ? encoded : String(value)]);
    }
  });

  const type = endpoint.request_body?.content_type;

  if (body !== undefined) {
    headers.push(["Content-Type", type]);
  }

  const isJson = Boolean(type?.includes("json"));

  return {
    method: endpoint.http_method,
    url: api.base_url + path + (query.length ? `?${query.join("&")}` : ""),
    headers,
    body,
    isJson,
    text: isJson ? json(body) : body,
  };
}

export function writeSample(language, details) {
  return LANGUAGES[language](buildRequest(details));
}
