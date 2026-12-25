# frozen_string_literal: true

module PageObjects
  module Modals
    class ApimCustomer < PageObjects::Modals::Base
      MODAL_SELECTOR = ".apim-customer-modal"

      def start_invitation
        body.click_button("Invite by email")
        self
      end

      def send_invitation(email)
        invitation.field("email").fill_in(email)
        invitation.submit
        self
      end

      def cancel_invitation
        body.click_button("Cancel invitation")
        self
      end

      def open_group
        body.click_link("Open the group")
        self
      end

      def answer_plan_request
        body.click_link("Answer request")
        self
      end

      def invitation
        PageObjects::Components::FormKit.new(".apim-owner-invite .form-kit")
      end

      def has_flash?(text)
        has_css?("#{MODAL_SELECTOR} #modal-alert", text: text)
      end

      def has_owner_note?(text)
        has_css?(".apim-owner-invite__about", text: text)
      end
    end
  end
end
