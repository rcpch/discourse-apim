# frozen_string_literal: true

module PageObjects
  module Components
    # An example of a call, which some people can also send
    class ApimRequest < PageObjects::Components::Base
      TRY = ".apim-request__try"
      SAVE = ".apim-request__save"

      def choose_language(name)
        find(".apim-request [role='tab']", text: name).click
        self
      end

      def show_key
        find(".apim-request__key").click
        self
      end

      def start_trying
        find(TRY).click
        self
      end

      def fill_in_parameter(name, value)
        fill_in(name, with: value)
        self
      end

      def fill_in_body(json)
        find(".apim-request__body").fill_in(with: json)
        self
      end

      def send_call
        find(".apim-request__form .btn-primary").click
        self
      end

      def save_example
        find(SAVE).click
        self
      end

      def let_people_send_it
        check(I18n.t("js.discourse_apim.request.allow_trying"))
        self
      end

      def has_code?(text)
        has_css?(".apim-request pre", text: text)
      end

      def has_focused_result?(text)
        has_css?(".apim-request__result:focus", text: text)
      end

      def has_no_way_to_try?
        has_css?(".apim-request") && has_no_css?(TRY)
      end

      # For people who could send it if they had one
      def has_link_to_get_key?
        has_css?(".apim-request a.btn[href$='/apim']")
      end

      def has_no_way_to_save?
        has_css?("#{SAVE}[disabled]")
      end

      # Without an example from the API's description or an admin
      def has_made_up_values?
        has_content?(I18n.t("js.discourse_apim.request.made_up"))
      end

      def has_no_made_up_values?
        has_no_content?(I18n.t("js.discourse_apim.request.made_up"))
      end
    end
  end
end
