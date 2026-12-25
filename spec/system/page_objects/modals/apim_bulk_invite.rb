# frozen_string_literal: true

module PageObjects
  module Modals
    class ApimBulkInvite < PageObjects::Modals::Base
      MODAL_SELECTOR = ".apim-bulk-invite-modal"
      PERSON = "#{MODAL_SELECTOR} .form-kit__field-checkbox"

      def write_message(text)
        PageObjects::Components::FormKit
          .new("#{MODAL_SELECTOR} .form-kit")
          .field("message")
          .fill_in(text)
        self
      end

      def leave_out(email)
        PageObjects::Components::FormKitField.new(find(PERSON, text: email)).uncheck
        self
      end

      def send_invitations(count)
        footer.click_button("Send #{count} invitations")
        self
      end

      # Only these, given as { email => something it says about them }
      def has_people?(people)
        has_css?(PERSON, count: people.size) &&
          people.all? do |email, about|
            has_css?(PERSON, text: /#{Regexp.escape(email)}.*#{about}/m)
          end
      end

      def has_problem?(text)
        has_css?("#{MODAL_SELECTOR} #modal-alert", text: text)
      end
    end
  end
end
