# frozen_string_literal: true

module PageObjects
  module Modals
    class ApimCustomer < PageObjects::Modals::Base
      MODAL_SELECTOR = ".apim-customer-modal"
      KEY_NOTICE = "#{MODAL_SELECTOR} .apim-key-control.apim-advice"
      IDLE_KEY = "#{MODAL_SELECTOR} .apim-idle-control"
      NOTE = "#{MODAL_SELECTOR} .apim-staff-note"

      # Takes each field's name, and what to put in it
      def fill_in(**values)
        values.each { |name, value| details.field(name.to_s).fill_in(value) }
        self
      end

      def choose_owner(name)
        chooser =
          PageObjects::Components::SelectKit.new("#{MODAL_SELECTOR} .email-group-user-chooser")
        chooser.expand
        chooser.search(name)
        chooser.select_row_by_value(name)
        self
      end

      def choose_agreed(choice)
        details.field("arrangement").component.find("select").select(choice)
        self
      end

      def save
        click_primary_button
        self
      end

      def add_note(text)
        body.click_button("Add a note")
        note_form.field("text").fill_in(text)
        note_form.submit
        self
      end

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

      def suspend_key(reason)
        body.click_button("Suspend key")
        key_form.field("reason").fill_in(reason)
        key_form.submit
        self
      end

      def turn_key_back_on
        body.click_button("Turn back on")
        PageObjects::Components::Dialog.new.click_yes
        self
      end

      def ask_for_replacement(reason, by:)
        body.click_button("Replace key")
        key_form.field("due_on").fill_in(by.iso8601)
        key_form.field("reason").fill_in(reason)
        key_form.submit
        self
      end

      def replace_key_now(reason)
        body.click_button("Replace key")
        key_form.field("what").select("now")
        key_form.field("reason").fill_in(reason)
        key_form.submit
        self
      end

      def withdraw_replacement_request
        body.click_button("Withdraw request")
        self
      end

      def ask_if_needed(message)
        body.click_button("Ask if still needed")
        question_form.field("message").fill_in(message)
        question_form.submit
        self
      end

      def say_still_needed
        body.click_button("They still need it")
        self
      end

      def details
        PageObjects::Components::FormKit.new(".apim-customer-modal__manage")
      end

      def question_form
        PageObjects::Components::FormKit.new("#{IDLE_KEY} .form-kit")
      end

      def key_form
        PageObjects::Components::FormKit.new(".apim-key-control .form-kit")
      end

      def invitation
        PageObjects::Components::FormKit.new(".apim-owner-invite .form-kit")
      end

      def note_form
        PageObjects::Components::FormKit.new("#{MODAL_SELECTOR} .apim-note-form")
      end

      def has_saved?
        has_flash?(I18n.t("js.discourse_apim.dashboard.details.saved"))
      end

      def has_chart?
        has_css?("#{MODAL_SELECTOR} .apim-chart canvas")
      end

      def has_no_usage?
        has_css?("#{MODAL_SELECTOR} .apim-details") && has_no_css?("#{MODAL_SELECTOR} .apim-usage")
      end

      def has_no_way_to_change_details?
        has_css?("#{MODAL_SELECTOR} .apim-details") && has_no_css?("#{MODAL_SELECTOR} form")
      end

      def has_focused_way_to_add_note?
        has_css?("#{MODAL_SELECTOR} .apim-add-note:focus")
      end

      def has_details?(**values)
        values.all? { |name, value| details.field(name.to_s).value == value }
      end

      # What's been done about the key, and why
      def has_key_notice?(text, reason)
        has_css?(KEY_NOTICE, text: /#{Regexp.escape(text)}.*#{Regexp.escape(reason)}/m)
      end

      def has_no_key_notice?
        has_button?("Suspend key") && has_no_css?(KEY_NOTICE)
      end

      # Whether they've been asked if they still need it, and what they said
      def has_idle_key?(text)
        has_css?(IDLE_KEY, text:)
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
