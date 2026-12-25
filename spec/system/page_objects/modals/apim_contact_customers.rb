# frozen_string_literal: true

module PageObjects
  module Modals
    class ApimContactCustomers < PageObjects::Modals::Base
      MODAL_SELECTOR = ".apim-contact-customers-modal"

      def write(title:, message: nil)
        form.field("title").fill_in(title)
        form.field("message").fill_in(message) if message
        self
      end

      def send_messages
        footer.click_button("Send")
        self
      end

      def copy_addresses
        body.click_button("Copy")
        self
      end

      def show_addresses
        body.find("summary").click
        self
      end

      def people
        PageObjects::Components::ApimPeople.new(MODAL_SELECTOR)
      end

      def has_written_title?(title)
        form.field("title").value == title
      end

      def has_no_way_to_message?
        has_css?("#{MODAL_SELECTOR} .copy-button") && has_no_css?("#{MODAL_SELECTOR} .form-kit")
      end

      def has_problem?(text)
        has_css?("#{MODAL_SELECTOR} #modal-alert.alert-error", text: text)
      end

      def has_notice?(text)
        has_css?("#{MODAL_SELECTOR} #modal-alert.alert-success", text: text)
      end

      private

      def form
        PageObjects::Components::FormKit.new("#{MODAL_SELECTOR} .form-kit")
      end
    end
  end
end
