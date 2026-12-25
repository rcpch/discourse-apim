# frozen_string_literal: true

module PageObjects
  module Pages
    class ApimApiHealth < PageObjects::Pages::Base
      PROBLEM = ".apim-api-health tr[data-problem]"

      def open_from_dashboard
        visit("/apim")
        find(".apim-staff-header").click_link("API health")
        self
      end

      def open_from_notification(api, text)
        find(".user-menu .discourse-apim-alert a", text: /#{Regexp.escape(api)}\s+#{text}/).click
        self
      end

      def show_more_problems
        find(".apim-api-health").click_button("Show")
        self
      end

      def has_count_in_tab?(count)
        has_css?(".apim-staff-header a.active", exact_text: "API health (#{count})")
      end

      def has_api?(name, text)
        has_css?(".apim-api-health tr[data-api]", text: /#{Regexp.escape(name)}.*#{text}/m)
      end

      def has_failures_column?
        has_css?(".apim-api-health th", exact_text: "Worked")
      end

      def has_no_failures_column?
        has_css?(".apim-api-health th", exact_text: "API") &&
          has_no_css?(".apim-api-health th", exact_text: "Worked")
      end

      # The latest first
      def has_problem?(position, text)
        has_css?("#{PROBLEM}:nth-child(#{position})", text: /#{text}/m)
      end

      def has_problems?(count:)
        has_css?(PROBLEM, count:)
      end

      def has_no_problems?
        has_text?("There haven't been any that we can see.") && has_no_css?(PROBLEM)
      end

      def has_focused_problem?(position)
        has_css?("#{PROBLEM}:nth-child(#{position}):focus")
      end
    end
  end
end
