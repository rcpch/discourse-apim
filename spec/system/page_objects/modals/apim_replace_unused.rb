# frozen_string_literal: true

module PageObjects
  module Modals
    class ApimReplaceUnused < PageObjects::Modals::Base
      MODAL_SELECTOR = ".apim-replace-unused-modal"

      def write_reason(text)
        form.field("reason").fill_in(text)
        self
      end

      def replace_keys(count)
        footer.click_button("Replace #{count} #{"key".pluralize(count)}")
        self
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
