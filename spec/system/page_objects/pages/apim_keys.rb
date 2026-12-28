# frozen_string_literal: true

module PageObjects
  module Pages
    class ApimKeys < PageObjects::Pages::Base
      API_PROBLEM = ".apim-key [data-api-problem]"
      NOTICE = ".apim-key-notice"
      STILL_NEEDED = ".apim-still-needed"
      SHOW_KEY = ".apim-show-key"
      REPLACING = ".apim-replacing"
      ABOUT = ".apim-key .apim-about"
      ABOUT_NEW = "#apim-about-new"

      def visit_for(user)
        visit("/u/#{user.username}/apim")
        self
      end

      def visit_for_group(group)
        visit("/g/#{group.name}/apim")
        self
      end

      def open_from_profile(user)
        visit("/u/#{user.username}/summary")
        find(".user-nav__apim a").click
        self
      end

      def open_from_group(group)
        visit("/g/#{group.name}")
        find(".group-nav__apim a").click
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

      # Fills in who and what a new key is for, and gets it
      def get_key(plan, organisation:, purpose:)
        find(plan_button(plan)).click
        new_key_form.field("organisation").fill_in(organisation)
        new_key_form.field("purpose").fill_in(purpose)
        new_key_form.submit
        self
      end

      # Also hides it
      def show_key
        find(SHOW_KEY).click
        self
      end

      def ask_for_help
        find(".apim-ask").click
        self
      end

      # The rest of these are how somebody using a keyboard would do it
      def press_get_key(plan)
        find(plan_button(plan)).send_keys(:enter)
        self
      end

      def press_cancel
        find("#{ABOUT_NEW} .btn-flat").send_keys(:enter)
        self
      end

      def press_enter_in_new_key_form(organisation:, purpose:)
        find("#{ABOUT_NEW} textarea").fill_in(with: purpose)
        find("#{ABOUT_NEW} input").send_keys(organisation, :enter)
        self
      end

      def press_edit
        find("#{ABOUT} .btn").send_keys(:enter)
        self
      end

      def add_to_organisation(text)
        find(".apim-key input:focus").send_keys(text, :enter)
        self
      end

      def press_show_key
        find(SHOW_KEY).send_keys(:enter)
        self
      end

      def press_replace_key
        find(".apim-replace-key").send_keys(:enter)
        PageObjects::Components::Dialog.new.click_yes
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

      # When their spare is about to stop working
      def check_and_replace_key(ending)
        click_button("Replace key")
        dialog = PageObjects::Components::Dialog.new
        dialog.has_content?("This key ends in #{ending}")
        dialog.click_danger
        self
      end

      def turn_off_old_key
        click_button("Turn off old key")
        PageObjects::Components::Dialog.new.click_danger
        self
      end

      # When they're asked if they still need a key
      def keep_key
        find(STILL_NEEDED).click_button("Yes, keep it on")
        self
      end

      def turn_off_key
        find(STILL_NEEDED).click_button("No, turn it off")
        self
      end

      def turn_key_back_on
        find(STILL_NEEDED).click_button("Turn it back on")
        self
      end

      def new_key_form
        PageObjects::Components::FormKit.new(ABOUT_NEW)
      end

      def plan_form
        PageObjects::Components::FormKit.new(".apim-plan-request .form-kit")
      end

      def has_key_for?(plan)
        has_css?(".apim-key", text: plan)
      end

      def has_plan?(description)
        has_css?(".apim-plan", text: description)
      end

      # Who has the key, and what for
      def has_about?(text)
        has_css?(ABOUT, text: text)
      end

      def has_figure?(value)
        has_css?(".apim-key .apim-figure", text: value)
      end

      def has_allowance?(text)
        has_css?(".apim-allowance", text: text)
      end

      def has_secret?(secret)
        has_css?(".apim-key code", text: secret)
      end

      def has_no_secret?(secret)
        has_css?(".apim-key") && has_no_css?("code", text: secret)
      end

      # The new one and the old one
      def has_keys_while_replacing?(*secrets)
        secrets.all? { |secret| has_css?("#{REPLACING} code", text: secret) }
      end

      def has_no_replacement?
        has_css?(SHOW_KEY) && has_no_css?(REPLACING)
      end

      # Of what to do with a new key
      def has_steps_done?(count:)
        has_css?(".apim-first-call .--done", count:)
      end

      def has_focused_plan?(plan)
        has_css?("#{plan_button(plan)}:focus")
      end

      def has_focused_new_key_form?
        has_css?("#{ABOUT_NEW} input:focus")
      end

      def has_focused_key?
        has_css?(".apim-key h3:focus")
      end

      def has_focused_edit?
        has_css?("#{ABOUT} .btn:focus")
      end

      def has_focused_show_key?
        has_css?("#{SHOW_KEY}:focus")
      end

      def has_focused_replacement?
        has_css?("#{REPLACING} h4:focus")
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

      def has_question?(text)
        has_css?(STILL_NEEDED, text:)
      end

      def has_no_question?
        has_css?(".apim-key") && has_no_css?(STILL_NEEDED)
      end

      def has_no_way_to_answer?
        has_css?(STILL_NEEDED) && has_no_css?("#{STILL_NEEDED} button")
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

      private

      def plan_button(plan)
        ".apim-plan[data-plan='#{plan}'] .btn"
      end
    end
  end
end
