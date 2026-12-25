# frozen_string_literal: true

module PageObjects
  module Modals
    class ApimAskIfNeeded < PageObjects::Modals::Base
      MODAL_SELECTOR = ".apim-ask-if-needed-modal"

      def write_message(text)
        PageObjects::Components::FormKit
          .new("#{MODAL_SELECTOR} .form-kit")
          .field("message")
          .fill_in(text)
        self
      end

      def send_messages(count)
        footer.click_button("Send #{count} messages")
        self
      end

      def people
        PageObjects::Components::ApimPeople.new(MODAL_SELECTOR)
      end
    end
  end
end
