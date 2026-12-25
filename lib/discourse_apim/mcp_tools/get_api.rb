# frozen_string_literal: true

module DiscourseApim
  module McpTools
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
        api = serialize(reference.api(arguments["api_id"]), ApiPageSerializer)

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
  end
end
