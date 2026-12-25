# frozen_string_literal: true

module PageObjects
  module Pages
    class ApimKeys < PageObjects::Pages::Base
      API_PROBLEM = ".apim-key [data-api-problem]"
      NOTICE = ".apim-key-notice"

      def visit_for(user)
        visit("/u/#{user.username}/apim")
        self
      end

      def open_from_notification(text)
        find(".user-menu .discourse-apim-alert a", text: text).click
        self
      end

      def open_years
        find("summary", text: "Calls by month and year").click
        self
      end

      def ask_for_plan(plan_id, reason:)
        click_button("Ask for a different plan")
        plan_form.field("plan_id").select(plan_id)
        plan_form.field("reason").fill_in(reason)
        plan_form.submit
        self
      end

      def withdraw_plan_request
        click_button("Withdraw request")
        self
      end

      def start_replacing_key
        click_button("Replace key")
        PageObjects::Components::Dialog.new.click_yes
        self
      end

      def turn_off_old_key
        click_button("Turn off old key")
        PageObjects::Components::Dialog.new.click_danger
        self
      end

      def plan_form
        PageObjects::Components::FormKit.new(".apim-plan-request .form-kit")
      end

      def has_key_for?(plan)
        has_css?(".apim-key", text: plan)
      end

      # What to do about the key's status
      def has_advice?(text)
        has_css?(".apim-advice", text: text)
      end

      def has_no_advice?(text)
        has_no_css?(".apim-advice", text: text)
      end

      # What your team has done about it or asked for, and why
      def has_notice?(text, reason)
        has_css?(NOTICE, text: /#{Regexp.escape(text)}.*#{Regexp.escape(reason)}/m)
      end

      def has_no_notice?
        has_css?(".apim-key") && has_no_css?(NOTICE)
      end

      def has_api_problem?(text)
        has_css?(API_PROBLEM, text: text)
      end

      def has_no_api_problem?
        has_no_css?(API_PROBLEM)
      end

      def has_other_plans?
        has_button?("Ask for a different plan")
      end

      def has_no_other_plans?
        has_no_button?("Ask for a different plan")
      end

      def has_plan_request?(text)
        has_css?(".apim-plan-request p", text: text)
      end

      # Latest year first
      def has_calls_by_year?(name, *calls)
        words = [name, *calls].flat_map { |text| text.to_s.split }
        has_css?(".apim-years tr", text: /\A#{words.join("\\s+")}\z/)
      end
    end
  end
end
