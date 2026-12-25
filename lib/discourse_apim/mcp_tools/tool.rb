# frozen_string_literal: true

module DiscourseApim
  module McpTools
    class Tool
      REQUIRED_SCOPES = [KEYS_SCOPE]

      def self.call(arguments:, request_context:)
        json = new(arguments, request_context).result.to_json
        result = JSON.parse(json)
        # Somebody could have put one in a note or an example, and not every site looks for them
        result = KeyGuard.clean(result) if KeyGuard.find(json).any?

        DiscourseMcp::ToolHelpers.text_and_structured(result)
      end

      def initialize(arguments, request_context)
        @arguments = arguments
        @request_context = request_context
        @guardian = request_context.guardian
      end

      private

      attr_reader :arguments, :request_context, :guardian

      def fail_with(name, **facts)
        raise DiscourseMcp::ToolError, I18n.t("discourse_apim.mcp.#{name}", **facts)
      end

      def serialize(object, serializer)
        serializer.new(object, scope: guardian, root: false).as_json
      end

      def url(path)
        "#{Discourse.base_url}#{path}" if path
      end

      # What the pages know about something, for use outside the site
      def with_url(details)
        details.except(:path).merge(url: url(details[:path]))
      end

      # Takes anything that has these, such as Health::Stats
      def last_30_days(figures)
        calls, rejected, average_ms = figures.calls, figures.rejected, figures.average_ms
        { successful_calls: calls - rejected, rejected_calls: rejected, average_ms: }
      end

      # On your team's dashboard
      def customer_url(key_id)
        url("/apim?key=#{key_id}")
      end
    end
  end
end
