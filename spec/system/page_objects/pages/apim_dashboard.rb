# frozen_string_literal: true

module PageObjects
  module Pages
    class ApimDashboard < PageObjects::Pages::Base
      def open
        visit("/apim")
        self
      end

      def filter_by(name)
        find("[data-filter='#{name}']").click
        self
      end

      def open_customer(name)
        find(".apim-customers").click_button(name)
        self
      end

      def edit_plan(name)
        find(".apim-plan-table").click_button("Edit #{name}")
        self
      end

      def has_plan?(name, text)
        has_css?(".apim-plan-table tr", text: /#{Regexp.escape(name)}.*#{Regexp.escape(text)}/m)
      end

      def has_customer?(name, text = nil)
        has_css?(".apim-customers tr[data-key-id]", text: /#{Regexp.escape(name)}.*#{text}/m)
      end

      def has_no_customer?(name)
        has_no_css?(".apim-customers tr[data-key-id]", text: name)
      end
    end
  end
end
