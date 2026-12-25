# frozen_string_literal: true

module DiscourseApim
  module McpTools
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
        apis = serialize(reference, ReferenceSerializer)[:apis]
        { apis: apis.map { |api| with_url(api.except(:restricted)) } }
      end
    end
  end
end
