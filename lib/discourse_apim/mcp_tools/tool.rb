# frozen_string_literal: true

module DiscourseApim
  module McpTools
    # Someone's own keys, and the API reference
    KEYS_SCOPE = "mcp:apim:read"
    # Every customer, for your team
    CUSTOMERS_SCOPE = "mcp:apim-customers:read"

    Schema = DiscourseMcp::OutputSchema
    UPDATED_AT = {
      type: %w[string null],
      description: "When the figures last came from Azure. Null if they haven't yet.",
    }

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

      def url(path)
        "#{Discourse.base_url}#{path}" if path
      end

      # What the pages know about something, for use outside the site
      def with_url(details)
        details.except(:path).merge(url: url(details[:path]))
      end

      # Takes anything that has these, such as Health::Stats
      def last_30_days(figures)
        calls, rejected, average_ms = %i[calls rejected average_ms].map { |name| figures[name] }
        { successful_calls: calls - rejected, rejected_calls: rejected, average_ms: }
      end

      # On your team's dashboard
      def customer_url(key_id)
        url("/apim?key=#{key_id}")
      end
    end

    # Adds up everything for every customer, for your team
    class TeamTool < Tool
      REQUIRED_SCOPES = [CUSTOMERS_SCOPE]

      # Assistants can only take in so much at once
      PAGE = {
        limit: {
          type: "integer",
          minimum: 1,
          maximum: 100,
          description: "25 if left out",
        },
        offset: {
          type: "integer",
          minimum: 0,
          description: "To carry on, use next_offset from the last result",
        },
      }

      def initialize(*)
        super
        guardian.ensure_can_see_apim_dashboard!
      end

      private

      def page_of(customers)
        from = arguments.fetch("offset", 0)
        to = from + arguments.fetch("limit", 25)

        {
          customers: (customers[from...to] || []).map { |customer| describe(customer) },
          total_customers: customers.size,
          next_offset: (to if to < customers.size),
        }
      end
    end
  end
end
