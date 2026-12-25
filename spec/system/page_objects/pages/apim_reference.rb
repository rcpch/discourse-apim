# frozen_string_literal: true

module PageObjects
  module Pages
    class ApimReference < PageObjects::Pages::Base
      def open_from_sidebar
        visit("/")
        find(".sidebar-section-link[data-link-name='apim-reference']").click
        self
      end

      def visit_endpoint(api, endpoint)
        visit("/apim/reference/#{api}/#{endpoint}")
        self
      end

      def open_endpoint(path)
        find(".apim-endpoints a", text: path).click
        self
      end

      def ask_a_question
        find(".apim-reference").click_button(I18n.t("js.discourse_apim.reference.ask"))
        self
      end

      def has_heading?(text)
        has_css?(".apim-reference h1", exact_text: text)
      end

      def has_description_of?(field)
        has_css?(".apim-fields", text: field)
      end
    end
  end
end
