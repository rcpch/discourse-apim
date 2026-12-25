# frozen_string_literal: true

module PageObjects
  module Components
    class ApimAssistant < PageObjects::Components::Base
      SECTION = ".apim-assistant"

      def open
        find("#{SECTION} summary").click
        self
      end

      def has_address?(address)
        has_css?("#{SECTION} code", text: address)
      end

      def has_no_section?
        has_css?(".apim-page") && has_no_css?(SECTION)
      end
    end
  end
end
