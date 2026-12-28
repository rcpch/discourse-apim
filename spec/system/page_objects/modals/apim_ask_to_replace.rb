# frozen_string_literal: true

module PageObjects
  module Modals
    class ApimAskToReplace < PageObjects::Modals::Base
      MODAL_SELECTOR = ".apim-ask-to-replace-modal"

      def write_reason(text)
        form.field("reason").fill_in(text)
        self
      end

      def replace_spares
        form.field("new_spare").toggle
        self
      end

      def send_messages(count)
        footer.click_button("Send #{count} #{"message".pluralize(count)}")
        self
      end

      def has_note?(text)
        body.has_css?(".apim-note", text:)
      end

      def people
        PageObjects::Components::ApimPeople.new(MODAL_SELECTOR)
      end

      private

      def form
        PageObjects::Components::FormKit.new("#{MODAL_SELECTOR} .form-kit")
      end
    end
  end
end
