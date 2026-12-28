# frozen_string_literal: true

module PageObjects
  module Components
    # Everyone a window is about to write to, or whose keys it'll change
    class ApimPeople < PageObjects::Components::Base
      def initialize(context)
        @person = "#{context} .apim-people .form-kit__field-checkbox"
      end

      def leave_out(name)
        PageObjects::Components::FormKitField.new(find(@person, text: name)).uncheck
        self
      end

      # Given as { name => something it says about them }
      def has_only?(people)
        has_css?(@person, count: people.size) &&
          people.all? do |name, about|
            has_css?(@person, text: /#{Regexp.escape(name)}.*#{Regexp.escape(about)}/m)
          end
      end
    end
  end
end
