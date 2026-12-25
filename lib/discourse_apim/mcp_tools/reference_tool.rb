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
  end
end
