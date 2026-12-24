# frozen_string_literal: true

module PageObjects
  module Pages
    class ApimKeys < PageObjects::Pages::Base
      def visit_for(user)
        visit("/u/#{user.username}/apim")
        self
      end

      def open_from_notification(text)
        find(".user-menu .discourse-apim-alert a", text: text).click
        self
      end

      def open_years
        find("summary", text: "Calls by month and year").click
        self
      end

      def has_key_for?(plan)
        has_css?(".apim-key", text: plan)
      end

      # Latest year first
      def has_calls_by_year?(name, *calls)
        words = [name, *calls].flat_map { |text| text.to_s.split }
        has_css?(".apim-years tr", text: /\A#{words.join("\\s+")}\z/)
      end
    end
  end
end
