# frozen_string_literal: true

module PageObjects
  module Modals
    class ApimDeclinePlan < PageObjects::Modals::Base
      def turn_down(reason)
        form.field("reason").fill_in(reason)
        form.submit
        self
      end

      def form
        PageObjects::Components::FormKit.new(".apim-decline-plan-modal .form-kit")
      end
    end
  end
end
