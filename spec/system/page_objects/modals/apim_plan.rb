# frozen_string_literal: true

module PageObjects
  module Modals
    class ApimPlan < PageObjects::Modals::Base
      def let_customers_ask
        form.field("requestable").check
        click_primary_button
        self
      end

      def choose_agreed(choice)
        form.field("arrangement").component.find("select").select(choice)
        click_primary_button
        self
      end

      private

      def form
        PageObjects::Components::FormKit.new(".apim-plan-modal .form-kit")
      end
    end
  end
end
