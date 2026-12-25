# frozen_string_literal: true

module DiscourseApim
  module McpTools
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
