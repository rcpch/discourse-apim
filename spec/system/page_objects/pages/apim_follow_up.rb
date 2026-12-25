# frozen_string_literal: true

module PageObjects
  module Pages
    # Who to contact, and who's paying
    class ApimFollowUp < PageObjects::Pages::Base
      CUSTOMER = ".apim-follow-up__customer"
      UNRECORDED = ".apim-who-pays__customer"
      EMAIL = ".apim-email"

      def open
        visit("/apim/follow-up")
        self
      end

      def open_from_dashboard
        visit("/apim")
        find(".apim-staff-header").click_link("Who to contact")
        self
      end

      def open_customer(name)
        customer(name).click_button(name, exact: true)
        self
      end

      def add_note(name, text, hide_for:)
        customer(name).find(".apim-add-note").click
        note_form.field("text").fill_in(text)
        note_form.field("hide_for").component.find("select").select(hide_for)
        note_form.submit
        self
      end

      def put_back(name)
        customer(name).find(".btn", text: "Put back").click
        self
      end

      def start_message(name)
        customer(name).find(".btn", text: "Message here").click
        self
      end

      def add_contact(name)
        customer(name).click_button(I18n.t("js.discourse_apim.follow_up.add_contact"))
        self
      end

      def choose_agreed(name, choice)
        customer(name).find("select").select(choice)
        self
      end

      # From the list of customers nobody's recorded that for
      def record_agreed(name, choice)
        find(UNRECORDED, text: name).find("select").select(choice)
        self
      end

      def email_link(name)
        customer(name).find(EMAIL)[:href]
      end

      def has_count_in_tab?(count)
        has_css?(".apim-staff-header a.active", exact_text: "Who to contact (#{count})")
      end

      def has_figure?(label, value, note)
        has_css?(".apim-figure", text: [label, value, note].join("\n"))
      end

      def has_customer?(name, text = nil)
        has_css?(CUSTOMER, text: /#{Regexp.escape(name)}.*#{text}/m)
      end

      # Listed for this reason, rather than hidden until later
      def has_customer_to_contact?(name, kind, text = nil)
        has_css?("[data-kind='#{kind}'] #{CUSTOMER}", text: /#{Regexp.escape(name)}.*#{text}/m)
      end

      def has_no_customer_to_contact?(name, kind)
        has_no_css?("[data-kind='#{kind}'] #{CUSTOMER}", text: name)
      end

      def has_no_customer?(name)
        has_no_css?("#{CUSTOMER}, #{UNRECORDED}", text: name)
      end

      def has_saved_agreement?(name)
        find(UNRECORDED, text: name).has_css?(".apim-saved .d-icon")
      end

      def has_no_way_to_record_agreements?
        has_css?(CUSTOMER) && has_no_css?(".apim-agreement")
      end

      def has_email?(name, address)
        customer(name).has_css?(EMAIL, text: address)
      end

      def has_no_email?(name)
        customer(name).has_no_css?(EMAIL)
      end

      def has_no_way_to_message?(name)
        customer(name).has_no_css?(".btn", text: "Message here")
      end

      def has_focused_heading?
        has_css?("#apim-to-contact:focus")
      end

      def has_focused_customer?(name)
        has_css?("#{CUSTOMER} .apim-link:focus", text: name)
      end

      private

      def customer(name)
        find(CUSTOMER, text: name)
      end

      def note_form
        PageObjects::Components::FormKit.new("#{CUSTOMER} .apim-note-form")
      end
    end
  end
end
