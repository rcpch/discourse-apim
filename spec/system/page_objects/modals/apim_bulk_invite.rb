# frozen_string_literal: true

module PageObjects
  module Modals
    class ApimBulkInvite < PageObjects::Modals::Base
      MODAL_SELECTOR = ".apim-bulk-invite-modal"

      def write_message(text)
        PageObjects::Components::FormKit
          .new("#{MODAL_SELECTOR} .form-kit")
          .field("message")
          .fill_in(text)
        self
      end

      def send_invitations(count)
        footer.click_button("Send #{count} invitations")
        self
      end

      def people
        PageObjects::Components::ApimPeople.new(MODAL_SELECTOR)
      end

      def has_problem?(text)
        has_css?("#{MODAL_SELECTOR} #modal-alert", text: text)
      end
    end
  end
end
