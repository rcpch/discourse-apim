# frozen_string_literal: true

module DiscourseApim
  module McpTools
    class ReferenceTool < Tool
      CONNECTION = %i[id name base_url key_header version_header version_query path]

      private

      def reference
        @reference ||= Reference.new(guardian)
      end

      # Descriptions are kept as HTML, for the pages
      def markdown(html)
        # Otherwise it runs headings into any list that comes next
        HtmlToMarkdown.new(html.gsub(%r{</h\d>}, '\0<br>')).to_markdown if html
      end

      # Which of their keys would work, or where to get one if none of them would
      def keys(details)
        keys = details[:keys].map { |key| { id: key[:id], plan: key[:name], group: key[:group] } }
        { your_keys: keys, get_a_key_url: url(details[:sign_up_path]) }
      end
    end

    class ListApis < ReferenceTool
      IDENTIFIER = "discourse_apim_list_apis"
      TITLE = "List APIs"
      DESCRIPTION = <<~TEXT.squish
        Lists the APIs whose reference the user can read here, with a summary of each, its base
        address and which header to send a key in.
      TEXT
      INPUT_SCHEMA = Schema.object
      OUTPUT_SCHEMA = Schema.object(apis: Schema::OBJECT_ARRAY)

      def result
        { apis: reference.index[:apis].map { |api| with_url(api.except(:restricted)) } }
      end
    end

    class GetApi < ReferenceTool
      IDENTIFIER = "discourse_apim_get_api"
      TITLE = "Get API"
      DESCRIPTION = <<~TEXT.squish
        Describes one API and lists its endpoints. Get api_id from discourse_apim_list_apis. For
        what to send to an endpoint, use discourse_apim_get_endpoint.
      TEXT
      INPUT_SCHEMA = Schema.object(api_id: Schema::STRING)
      OUTPUT_SCHEMA =
        Schema.object(
          api: Schema::OBJECT,
          description: Schema::STRING_OR_NULL,
          endpoints: Schema::OBJECT_ARRAY,
          your_keys: Schema::OBJECT_ARRAY,
          get_a_key_url: Schema::STRING_OR_NULL,
        )

      def result
        api = reference.api(arguments["api_id"])

        {
          api: with_url(CONNECTION.index_with { |detail| api[detail] }),
          description: markdown(api[:description]),
          endpoints: api[:endpoints].map { |endpoint| with_url(endpoint) },
          **keys(api),
        }
      rescue ActiveRecord::RecordNotFound
        fail_with("api_not_found")
      end
    end

    class GetEndpoint < ReferenceTool
      IDENTIFIER = "discourse_apim_get_endpoint"
      TITLE = "Get API endpoint"
      DESCRIPTION = <<~TEXT.squish
        Shows how to call one endpoint: its parameters, what to send with an example, what comes
        back, which of the user's keys would work and what people have said about it here. Get
        endpoint_id from discourse_apim_get_api. In code, read the key from an environment variable
        or a secret store rather than writing it in, and don't ask the user to paste it.
      TEXT
      INPUT_SCHEMA = Schema.object(api_id: Schema::STRING, endpoint_id: Schema::STRING)
      OUTPUT_SCHEMA =
        Schema.object(
          api: Schema::OBJECT,
          endpoint: Schema::OBJECT,
          description: Schema::STRING_OR_NULL,
          parameters: Schema::OBJECT_ARRAY,
          request_body: {
            type: %w[object null],
          },
          example: Schema::OBJECT,
          example_is_made_up: Schema::BOOLEAN,
          responses: Schema::OBJECT_ARRAY,
          your_keys: Schema::OBJECT_ARRAY,
          get_a_key_url: Schema::STRING_OR_NULL,
          topics: Schema::OBJECT_ARRAY,
        )

      def result
        endpoint = reference.endpoint(arguments["api_id"], arguments["endpoint_id"])
        about = %i[id name http_method url_path tag deprecated path]

        {
          api: with_url(endpoint[:api]),
          endpoint: with_url(endpoint.slice(*about)),
          description: markdown(endpoint[:description]),
          parameters: endpoint[:parameters].map { |parameter| describe(parameter) },
          request_body: endpoint[:request_body] && describe(endpoint[:request_body]),
          example: endpoint[:example],
          example_is_made_up: endpoint[:made_up],
          responses: endpoint[:responses].map { |response| describe(response) },
          **keys(endpoint),
          topics: topics(endpoint),
        }
      rescue ActiveRecord::RecordNotFound
        fail_with("endpoint_not_found")
      end

      private

      def describe(details)
        fields = details["fields"]&.map { |field| describe(field) }
        described = { "description" => markdown(details["description"]), "fields" => fields }
        details.merge(described.compact)
      end

      # Only if they've agreed to let it read topics
      def topics(endpoint)
        return [] if !request_context.has_scopes?(DiscourseMcp::Scopes::CONTENT_READ)
        endpoint[:topics].map { |topic| with_url(topic) }
      end
    end
  end
end
