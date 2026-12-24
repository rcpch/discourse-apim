# frozen_string_literal: true

module PageObjects
  module Components
    class ApimCustomerSummary < PageObjects::Components::Base
      def initialize(context = "#topic")
        @context = context
      end

      def open_key(customer)
        context_component.find(".apim-customer-summary").click_button(customer)
        self
      end

      def has_heading?(text)
        has_css?("#{@context} .apim-customer-summary h2", exact_text: text)
      end

      def has_customer_key?(customer, *details)
        words = [customer, *details].map { |text| Regexp.escape(text) }.join(".*")
        has_css?("#{@context} .apim-customer-summary li", text: /#{words}/m)
      end

      def has_note?(text)
        has_css?("#{@context} .apim-customer-summary__header .apim-note", text: text)
      end

      def has_no_summary?
        has_no_css?("#{@context} .apim-customer-summary")
      end
    end
  end
end
