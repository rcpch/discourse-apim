# frozen_string_literal: true

require_relative "mcp_tools/tool"
require_relative "mcp_tools/keys"
require_relative "mcp_tools/reference"
require_relative "mcp_tools/customers"

module DiscourseApim
  # What people can have an AI assistant look up for them, through Discourse's MCP server. None of
  # these change anything, and each is off until an admin turns it on there.
  module McpTools
    TOOLS = [
      ListKeys,
      GetKeyUsage,
      ListApis,
      GetApi,
      GetEndpoint,
      ListCustomers,
      GetUsageReport,
      GetApiHealth,
    ]

    def self.register(plugin)
      TOOLS.each do |tool|
        for_team = tool.ancestors.include?(TeamTool)

        plugin.register_mcp_tool(
          tool::IDENTIFIER,
          title: tool::TITLE,
          description: tool::DESCRIPTION,
          implementation: tool,
          input_schema: tool::INPUT_SCHEMA,
          output_schema: tool::OUTPUT_SCHEMA,
          required_scopes: tool::REQUIRED_SCOPES,
          annotations: {
            readOnlyHint: true,
            destructiveHint: false,
            idempotentHint: true,
            openWorldHint: false,
          },
          risk: for_team ? :administration : :read,
          # So that other people don't have to wait for it
          defer: for_team,
          availability: -> { DiscourseApim.configured? },
        )
      end
    end
  end
end
