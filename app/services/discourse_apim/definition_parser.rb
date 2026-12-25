# frozen_string_literal: true

module DiscourseApim
  # Turns the OpenAPI document Azure has for an API into what our reference pages show:
  # each endpoint, with its fields as a flat list and an example that's fit to copy.
  class DefinitionParser
    # Change this to have every API's document read again
    VERSION = 2

    METHODS = %w[get post put patch delete head options]
    # Some responses refer to themselves, so we have to stop somewhere
    MAX_DEPTH = 5
    MAX_FIELDS = 200
    LIMITS = %w[minimum maximum minLength maxLength pattern]

    # Descriptions are in Markdown. This is everything in it that isn't about a forum, such as
    # mentions.
    MARKDOWN = {
      features_override: %w[code table],
      markdown_it_rules: %w[
        autolink
        backticks
        blockquote
        code
        emphasis
        entity
        escape
        fence
        heading
        hr
        html_block
        html_inline
        image
        link
        linkify
        list
        newline
        strikethrough
        table
      ],
    }

    # As HTML. top is the level its highest headings should be, to follow on from the page's own.
    def self.describe(text, top: 2)
      return if text.blank?

      html = Nokogiri::HTML5.fragment(PrettyText.cook(text, MARKDOWN))
      # Some people put "-" when they've nothing to say, which makes an empty list
      return if html.text.blank? && !html.at_css("img")

      headings = html.css("h1, h2, h3, h4, h5, h6")
      highest = headings.map { |heading| heading.name[1].to_i }.min
      headings.each { |h| h.name = "h#{[h.name[1].to_i - highest + top, 6].min}" }
      html.to_html
    end

    # Azure makes up examples for APIs that come without any, with values like "string" and
    # 0. Calls made with them fail.
    def self.filler?(example)
      return true if example == "string" || example == {}
      return false if !example.is_a?(Hash) && !example.is_a?(Array)

      values = example.is_a?(Hash) ? example.values : example
      numbers = values.grep(Numeric)
      values.any? { |value| filler?(value) } || (numbers.any? && numbers.all?(&:zero?))
    end

    def initialize(document)
      @document = document
      @descriptions = {}
    end

    def operations
      endpoints =
        (@document["paths"] || {}).flat_map do |path, item|
          item
            .select { |method, _| METHODS.include?(method) }
            .map { |method, operation| [path, method, operation, item["parameters"]] }
        end

      endpoints.each_with_index.map do |(path, method, operation, shared), position|
        {
          azure_id: operation["operationId"] || "#{method} #{path}".parameterize,
          position: position,
          http_method: method.upcase,
          path: path,
          name: name(operation, method, path),
          description: describe(operation["description"]),
          tag: operation["tags"]&.first,
          deprecated: operation["deprecated"] == true,
          parameters: parameters([*shared, *operation["parameters"]]),
          request_body: content(resolve(operation["requestBody"]), sending: true),
          responses: responses(operation["responses"] || {}),
        }
      end
    end

    private

    # The same few often appear many times
    def describe(text)
      @descriptions[text] ||= self.class.describe(text)
    end

    # APIs often have the endpoint's internal name here, which says less than its address
    def name(operation, method, path)
      summary = operation["summary"].to_s.strip.delete_suffix(".")
      internal = summary.casecmp?(method) || summary == operation["operationId"]
      summary.present? && !internal ? summary.truncate(250) : path
    end

    def parameters(list)
      list
        .map { |parameter| resolve(parameter) }
        .select { |parameter| %w[path query header].include?(parameter["in"]) }
        .map do |parameter|
          schema = simplify(parameter["schema"])
          example = [parameter["example"], first_example(parameter["examples"])].compact.first

          {
            name: parameter["name"],
            in: parameter["in"],
            required: parameter["in"] == "path" || parameter["required"] == true,
            description: describe(parameter["description"].presence || schema["description"]),
            example: example.nil? ? schema["example"] || schema["default"] : example,
            **facts(schema),
          }.compact
        end
    end

    def responses(list)
      list.map do |code, response|
        response = resolve(response)
        {
          code: code,
          description: describe(response["description"]),
          **(content(response, sending: false) || {}),
        }.compact
      end
    end

    # The body of a request or response
    def content(body, sending:)
      types = body["content"]
      return if types.blank?

      type = types.keys.find { |name| name.include?("json") } || types.keys.first
      details = types[type]
      schema = simplify(details["schema"])
      example = [details["example"], first_example(details["examples"])].compact.first
      made_up = example.nil? || self.class.filler?(example)
      # For a response, the list of fields says more than made up values would
      example = sending ? sample(schema) : nil if made_up

      {
        content_type: type,
        type: (type_name(schema) if schema.present?),
        fields: fields(schema),
        example: example,
        made_up: (true if sending && made_up),
      }.compact
    end

    def first_example(examples)
      examples = examples.values if examples.is_a?(Hash)
      example = resolve(examples&.first)
      example.is_a?(Hash) ? example["value"] : nil
    end

    def fields(schema, parents = [], found = [])
      # A list's fields are those of each thing in it
      schema = simplify(schema["items"]) while schema["type"] == "array"
      required = schema["required"] || []

      (schema["properties"] || {}).each do |name, property|
        break if found.size >= MAX_FIELDS

        property = simplify(property)
        found << {
          name: name,
          within: parents.join(".").presence,
          required: required.include?(name),
          description: describe(property["description"]),
          example: property["example"],
          default: property["default"],
          **facts(property),
        }.compact

        name = "#{name}[]" if property["type"] == "array"
        fields(property, [*parents, name], found) if parents.size + 1 < MAX_DEPTH
      end

      found
    end

    def facts(schema)
      limits = schema.slice(*LIMITS).transform_keys { |name| name.underscore.to_sym }

      # Not needed for validation, but the largest numbers a type can hold are just noise
      limits.reject! { |_, value| value.is_a?(Numeric) && value.abs >= 2**31 - 1 }
      { type: type_name(schema), allowed: schema["enum"]&.compact.presence, **limits }.compact
    end

    # The same way TypeScript writes them, so they don't need translating
    def type_name(schema)
      if schema["options"]
        return schema["options"].map { |option| type_name(option) }.uniq.join(" | ")
      end

      type = schema["type"] || ("object" if schema["properties"])
      case type
      when "array"
        "array<#{type_name(simplify(schema["items"]))}>"
      when "string"
        schema["format"].presence || type
      else
        type || "any"
      end
    end

    # A value that has a good chance of being accepted. Only what's required, as people can
    # see the rest in the list of fields.
    def sample(schema, depth = 0)
      return schema["example"] if schema.key?("example") && !self.class.filler?(schema["example"])
      return schema["default"] if !schema["default"].nil?
      return schema["enum"].compact.first if schema["enum"].present?
      return sample(schema["options"].first, depth) if schema["options"]
      return sample_object(schema, depth) if schema["properties"]

      case schema["type"]
      when "array"
        depth < MAX_DEPTH ? [sample(simplify(schema["items"]), depth + 1)] : []
      when "string"
        sample_text(schema["format"])
      when "integer", "number"
        schema["minimum"] || 1
      when "boolean"
        false
      else
        {}
      end
    end

    def sample_object(schema, depth)
      return {} if depth >= MAX_DEPTH

      properties = schema["properties"].transform_values { |property| simplify(property) }
      properties = properties.reject { |_, property| property["readOnly"] }
      required = properties.slice(*schema["required"])

      (required.presence || properties).transform_values { |property| sample(property, depth + 1) }
    end

    def sample_text(format)
      case format
      when "date"
        "2024-01-31"
      when "date-time"
        "2024-01-31T09:30:00Z"
      when "uuid"
        "123e4567-e89b-12d3-a456-426614174000"
      when "email"
        "someone@example.com"
      when "uri"
        "https://example.com"
      else
        "text"
      end
    end

    # Follows references, and turns schemas made of several others into one
    def simplify(node, depth = 0)
      schema = resolve(node)
      return {} if !schema.is_a?(Hash) || depth > MAX_DEPTH

      parts = (schema["allOf"] || []).map { |part| simplify(part, depth + 1) }
      schema = [*parts, schema.except("allOf")].reduce { |all, part| merge(all, part) }

      options = schema["anyOf"] || schema["oneOf"]
      return schema if !options

      options = options.map { |option| simplify(option, depth + 1) }.reject { |o| null?(o) }
      schema = schema.except("anyOf", "oneOf")
      return options.first.merge(schema) if options.one?
      options.any? ? schema.merge("options" => options) : schema
    end

    def merge(one, other)
      one.merge(other) do |name, a, b|
        case name
        when "properties"
          a.merge(b)
        when "required"
          a | b
        else
          b
        end
      end
    end

    # How older versions of OpenAPI have to say that a value can be left out
    def null?(schema)
      schema["type"] == "null" || schema["enum"] == [nil]
    end

    def resolve(node)
      followed = []

      while node.is_a?(Hash) && node["$ref"].is_a?(String)
        reference = node["$ref"]
        return {} if followed.include?(reference) || !reference.start_with?("#/")

        followed << reference
        names = reference.delete_prefix("#/").split("/")
        node = @document.dig(*names.map { |name| name.gsub("~1", "/").gsub("~0", "~") })
      end

      node || {}
    end
  end
end
