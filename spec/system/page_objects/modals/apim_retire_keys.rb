# frozen_string_literal: true

module PageObjects
  module Modals
    class ApimRetireKeys < PageObjects::Modals::Base
      MODAL_SELECTOR = ".apim-retire-keys-modal"

      def turn_off_keys(count)
        footer.click_button("Turn off #{count} #{"key".pluralize(count)}")
        self
      end

      def people
        PageObjects::Components::ApimPeople.new(MODAL_SELECTOR)
      end
    end
  end
end
