# frozen_string_literal: true

module PageObjects
  module Pages
    # Where people without an account say if they still need their keys
    class ApimUnusedKeys < PageObjects::Pages::Base
      KEY = ".apim-unused-keys section"

      def open_from(email)
        visit(email.text_part.decoded[%r{/apim/unused-keys/\h+}])
        self
      end

      def keep(plan)
        find(KEY, text: plan).click_button("Yes, keep it on")
        self
      end

      def turn_off(plan)
        find(KEY, text: plan).click_button("No, turn it off")
        self
      end

      def turn_back_on(plan)
        find(KEY, text: plan).click_button("Turn it back on")
        self
      end

      def has_key?(plan, text)
        has_css?(KEY, text: /#{Regexp.escape(plan)}.*#{Regexp.escape(text)}/m)
      end
    end
  end
end
