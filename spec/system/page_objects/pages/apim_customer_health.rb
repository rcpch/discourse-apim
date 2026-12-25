# frozen_string_literal: true

module PageObjects
  module Pages
    class ApimCustomerHealth < PageObjects::Pages::Base
      ORGANISATION = ".apim-health tr[data-key-id]"
      MISSING = ".apim-health__missing"

      def open
        visit("/apim/customer-health")
        self
      end

      def open_from_dashboard
        visit("/apim")
        find(".apim-staff-header").click_link("Customer health")
        self
      end

      def filter_by(name)
        find("[data-filter='#{name}']").click
        self
      end

      def search_for(text)
        find(".apim-organisation-list .filter-input").fill_in(with: text)
        self
      end

      def open_key(name)
        find(".apim-health").click_button(name)
        self
      end

      def has_figure?(label, value, note)
        has_css?(".apim-figure", text: [label, value, note].join("\n"))
      end

      def has_organisation?(name, text = nil)
        has_css?(ORGANISATION, text: /#{Regexp.escape(name)}.*#{text}/m)
      end

      def has_no_organisation?(name)
        has_no_css?(ORGANISATION, text: name)
      end

      def has_only_organisation?(name)
        has_css?(ORGANISATION, count: 1, text: name)
      end

      def has_no_matches?
        has_content?(I18n.t("js.discourse_apim.organisations.no_matches"))
      end

      def has_calls?(name, calls)
        organisation(name).has_css?(".apim-health__calls", text: calls)
      end

      # Drawn as bars, with a description for people who can't see them
      def has_chart?(name)
        organisation(name).has_css?("svg[role='img']")
      end

      def has_limit?(name, text)
        organisation(name).has_css?(".apim-health__limit", text: text)
      end

      def has_agreement?(name, text)
        organisation(name).has_css?(".apim-health__agreed", text: text)
      end

      def has_step?(name, text)
        organisation(name).has_css?(".apim-health__step", text: text)
      end

      def has_keys?(name, count:)
        organisation(name).has_css?(".apim-link", count:)
      end

      def has_forum_link?(name, text, href:)
        organisation(name).has_link?(text, href:, exact: true)
      end

      def has_focused_key?(name)
        has_css?("#{ORGANISATION} .apim-link:focus", text: name)
      end

      # What your team could fill in
      def has_missing_details?
        has_css?(MISSING)
      end

      def has_no_missing_details?
        has_css?(ORGANISATION) && has_no_css?(MISSING)
      end

      private

      def organisation(name)
        find(ORGANISATION, text: name)
      end
    end
  end
end
