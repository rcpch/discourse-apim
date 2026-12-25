# frozen_string_literal: true

module PageObjects
  module Modals
    class ApimCustomer < PageObjects::Modals::Base
      MODAL_SELECTOR = ".apim-customer-modal"
      NOTE = "#{MODAL_SELECTOR} .apim-staff-note"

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

      def open_message(title)
        find(NOTE, text: title).click_link(title)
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

      def has_note?(text, about)
        has_css?(NOTE, text: /#{Regexp.escape(text)}.*#{Regexp.escape(about)}/m)
      end

      def has_no_notes?
        has_css?("#{MODAL_SELECTOR} .apim-notes") && has_no_css?(NOTE)
      end

      def has_owner_note?(text)
        has_css?(".apim-owner-invite__about", text: text)
      end
    end
  end
end
