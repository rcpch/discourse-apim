# frozen_string_literal: true

module PageObjects
  module Pages
    class ApimUsage < PageObjects::Pages::Base
      def open_from_dashboard
        visit("/apim")
        find(".apim-staff-header").click_link("Usage")
        self
      end

      def choose_year(name)
        find(".apim-usage-report__year").select(name)
        self
      end

      def choose_month(name)
        find(".apim-usage-report__month").select(name)
        self
      end

      def open_month(name)
        find(".apim-usage-months").click_link(name)
        self
      end

      def filter_by(name)
        find("[data-filter='#{name}']").click
        self
      end

      def search_for(text)
        find(".apim-organisation-list .filter-input").fill_in(with: text)
        self
      end

      def open_organisation(name)
        click_button(name)
        self
      end

      def has_heading?(text)
        has_css?("#apim-usage-title", exact_text: text)
      end

      def has_focused_heading?
        has_css?("#apim-usage-title:focus")
      end

      def has_figure?(label, value, note = nil)
        has_css?(".apim-figure", text: [label, value, *note].join("\n"))
      end

      def has_no_figure?(label)
        has_no_css?(".apim-figure dt", exact_text: label)
      end

      def has_month?(name, calls:, organisations:)
        has_css?(".apim-usage-months tbody tr", text: /#{name}\s+#{calls}\s+#{organisations}/)
      end

      def has_no_months?
        has_no_css?(".apim-usage-months")
      end

      def has_organisation?(name, text = nil)
        has_css?(".apim-usage-report tr[data-key-id]", text: /#{Regexp.escape(name)}.*#{text}/m)
      end

      def has_no_organisation?(name)
        has_no_css?(".apim-usage-report tr[data-key-id]", text: name)
      end
    end
  end
end
