# frozen_string_literal: true

module PageObjects
  module Modals
    class ApimPlan < PageObjects::Modals::Base
      def let_customers_ask
        body.check("Let customers ask to move to this plan")
        click_primary_button
        self
      end
    end
  end
end
