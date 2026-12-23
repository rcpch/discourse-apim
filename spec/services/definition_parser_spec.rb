# frozen_string_literal: true

RSpec.describe DiscourseApim::DefinitionParser do
  def parse(paths, schemas: {})
    described_class.new({ "paths" => paths, "components" => { "schemas" => schemas } }).operations
  end

  def json(schema, **details)
    { "content" => { "application/json" => { "schema" => schema, **details.stringify_keys } } }
  end

  def request(schema, schemas: {}, **details)
    operation = { "requestBody" => json(schema, **details) }
    parse({ "/x" => { "post" => operation } }, schemas:).sole[:request_body]
  end

  def object(properties, required: [])
    { "type" => "object", "properties" => properties, "required" => required }
  end

  it "lists endpoints in the order they're written" do
    operations =
      parse(
        {
          "/b" => {
            "post" => {
              "operationId" => "add",
              "summary" => "Add one.",
              "tags" => %w[Things Other],
              "deprecated" => true,
            },
            "get" => {
              "summary" => "GET",
            },
          },
          "/a" => {
            "get" => {
              "operationId" => "list_a",
              "summary" => "list_a",
            },
          },
        },
      )

    expect(operations.map { |o| o.slice(:azure_id, :http_method, :name, :tag, :deprecated) }).to eq(
      [
        { azure_id: "add", http_method: "POST", name: "Add one", tag: "Things", deprecated: true },
        # Internal names say less than the address
        { azure_id: "get-b", http_method: "GET", name: "/b", tag: nil, deprecated: false },
        { azure_id: "list_a", http_method: "GET", name: "/a", tag: nil, deprecated: false },
      ],
    )
    expect(operations.map { |o| o[:position] }).to eq([0, 1, 2])
  end

  it "includes the parameters that a path's endpoints share" do
    postcode = {
      "name" => "postcode",
      "in" => "path",
      "schema" => {
        "type" => "string",
        "maxLength" => 8,
        "example" => "SW1A 1AA",
      },
    }
    year = {
      "name" => "year",
      "in" => "query",
      "required" => true,
      "description" => "Which survey",
      "schema" => {
        "type" => "integer",
        "enum" => [2015, 2019],
        "maximum" => 2_147_483_647,
      },
    }
    session = { "name" => "session", "in" => "cookie" }
    item = { "parameters" => [postcode], "get" => { "parameters" => [year, session] } }

    expect(parse({ "/areas/{postcode}" => item }).sole[:parameters]).to eq(
      [
        {
          name: "postcode",
          in: "path",
          required: true,
          example: "SW1A 1AA",
          type: "string",
          max_length: 8,
        },
        {
          name: "year",
          in: "query",
          required: true,
          description: "<p>Which survey</p>",
          type: "integer",
          allowed: [2015, 2019],
        },
      ],
    )
  end

  it "flattens nested fields, following references" do
    schemas = {
      "Person" =>
        object(
          {
            "born" => {
              "type" => "string",
              "format" => "date",
            },
            "visits" => {
              "$ref" => "#/components/schemas/Visits",
            },
          },
          required: ["born"],
        ),
      "Visits" => {
        "type" => "array",
        "items" => {
          "$ref" => "#/components/schemas/Visit",
        },
      },
      "Visit" => {
        "allOf" => [
          object({ "id" => { "type" => "integer" } }, required: ["id"]),
          object({ "note" => { "anyOf" => [{ "type" => "string" }, { "type" => "null" }] } }),
        ],
      },
    }
    fields = request({ "$ref" => "#/components/schemas/Person" }, schemas:)[:fields]

    expect(fields).to eq(
      [
        { name: "born", required: true, type: "date" },
        { name: "visits", required: false, type: "array of object" },
        { name: "id", within: "visits[]", required: true, type: "integer" },
        { name: "note", within: "visits[]", required: false, type: "string" },
      ],
    )
  end

  it "copes with schemas that contain themselves, or aren't there" do
    folder =
      object(
        {
          "folders" => {
            "type" => "array",
            "items" => {
              "$ref" => "#/components/schemas/Folder",
            },
          },
        },
      )
    schemas = { "Folder" => folder, "Loop" => { "$ref" => "#/components/schemas/Loop" } }

    expect(request({ "$ref" => "#/components/schemas/Folder" }, schemas:)[:fields].size).to eq(5)
    %w[#/components/schemas/Loop #/components/schemas/Missing https://example.com/x].each do |ref|
      expect(request({ "$ref" => ref }, schemas:)).to include(fields: [])
    end
  end

  describe "examples" do
    let(:schema) do
      object(
        {
          "sex" => {
            "type" => "string",
            "enum" => %w[male female],
          },
          "measured_on" => {
            "type" => "string",
            "format" => "date",
          },
          "weeks" => {
            "type" => "integer",
            "minimum" => 22,
          },
          "note" => {
            "type" => "string",
          },
          "id" => {
            "type" => "integer",
            "readOnly" => true,
          },
        },
        required: %w[sex measured_on weeks id],
      )
    end

    it "are the API's own, if it has any" do
      expect(request(schema, example: { "sex" => "female" })).to include(
        example: {
          "sex" => "female",
        },
      )
      named = request(schema, examples: { "first" => { "value" => { "sex" => "male" } } })
      expect(named).to include(example: { "sex" => "male" })
      expect(named).not_to include(:made_up)
    end

    it "are made up from what's required, rather than using Azure's" do
      azures = { "sex" => "male", "measured_on" => "string", "weeks" => 0, "note" => {} }

      [request(schema), request(schema, example: azures)].each do |body|
        expect(body).to include(
          made_up: true,
          example: {
            "sex" => "male",
            "measured_on" => "2024-01-31",
            "weeks" => 22,
          },
        )
      end
    end

    it "aren't made up for responses" do
      responses = {
        "200" => {
          "description" => "Fine",
          **json(schema, example: { "sex" => "string" }),
        },
      }
      response = parse({ "/x" => { "get" => { "responses" => responses } } }).sole[:responses].sole

      expect(response).to include(
        code: "200",
        description: "<p>Fine</p>",
        content_type: "application/json",
      )
      expect(response).not_to include(:example, :made_up)
      expect(response[:fields].size).to eq(5)
    end
  end

  it "turns descriptions into safe HTML, with headings that fit the page" do
    html = described_class.describe(<<~MARKDOWN)
      # Growth
      ### Units
      Send **centimetres** as `height`, @jane.

      | a | b |
      |---|---|
      | 1 | 2 |

      <script>alert(1)</script> [x](javascript:alert(1)) <b onclick="alert(1)">bold</b>
    MARKDOWN

    expect(html).to include("<h2>Growth</h2>", "<h4>Units</h4>", "<strong>centimetres</strong>")
    expect(html).to include("<code>height</code>, @jane", "<th>a</th>", "<b>bold</b>")
    expect(html).not_to match(/<script|onclick|href="javascript/)
    expect(described_class.describe("## Price", top: 5)).to eq("<h5>Price</h5>")
    expect(["", "-"].map { |text| described_class.describe(text) }).to all(be_nil)
  end

  it "has nothing to say about an empty document" do
    expect(described_class.new({}).operations).to eq([])
  end
end
