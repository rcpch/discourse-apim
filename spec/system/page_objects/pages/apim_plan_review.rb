# frozen_string_literal: true

module PageObjects
  module Pages
    # A customer's request for a different plan, in Discourse's review queue
    class ApimPlanReview < PageObjects::Pages::Review
      def approve
        click_button("Approve and move the key")
        self
      end

      def turn_down
        click_button("Turn down")
        self
      end

      def has_details?(*details)
        details.all? { |text| has_css?(".apim-plan-review", text: text) }
      end

      def has_status?(text)
        has_css?(".review-item__status", text: text)
      end
    end
  end
end
