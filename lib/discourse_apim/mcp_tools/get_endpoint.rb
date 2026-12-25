# frozen_string_literal: true

module DiscourseApim
  module McpTools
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
        page = reference.endpoint(arguments["api_id"], arguments["endpoint_id"])
        endpoint = serialize(page, EndpointPageSerializer)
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
