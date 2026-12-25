# frozen_string_literal: true

module PageObjects
  module Components
    # How often someone gets reports about their keys, or your team its summary
    class ApimReportChoice < PageObjects::Components::Base
      SECTION = ".apim-reports"
      NAME = "apim-report-frequency"

      def choose(frequency)
        page.choose(NAME, option: frequency)
        self
      end

      # Moves from one choice to the next with a keyboard
      def press_down_from(frequency)
        find(option(frequency)).send_keys(:down)
        self
      end

      def has_choice?(frequency)
        has_checked_field?(NAME, with: frequency)
      end

      def has_focused_choice?(frequency)
        has_css?("#{option(frequency)}:checked:focus")
      end

      def has_saved?
        has_css?("#{SECTION} .apim-saved .d-icon")
      end

      private

      def option(frequency)
        "#{SECTION} input[value='#{frequency}']"
      end
    end
  end
end
