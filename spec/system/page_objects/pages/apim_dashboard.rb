# frozen_string_literal: true

module PageObjects
  module Pages
    class ApimDashboard < PageObjects::Pages::Base
      CUSTOMER = ".apim-customers tr[data-key-id]"
      DOWNLOAD = "/apim/dashboard/customers.csv"
      INVITE_ALL = ".apim-customers__invite"
      ASK_IF_NEEDED = ".apim-customers__ask"
      ATTENTION = ".apim-attention li"
      ERROR = ".apim-dashboard .alert-error"

      def open
        visit("/apim")
        self
      end

      def open_from_sidebar
        visit("/")
        click_link(I18n.t("js.discourse_apim.dashboard.title"))
        self
      end

      # Straight to one customer's window
      def open_key(key)
        visit("/apim?key=#{key.id}")
        self
      end

      def open_notification(text)
        find(notification, text: text).click
        self
      end

      # Before anything's been copied
      def fetch_everything
        find(".empty-state__cta .btn").click
        self
      end

      def filter_by(name)
        find("[data-filter='#{name}']").click
        self
      end

      def search_for(text)
        find(".apim-customers .filter-input").fill_in(with: text)
        self
      end

      def choose_plan(name)
        choose_from("plan", name)
      end

      def choose_agreed(name)
        choose_from("agreed", name)
      end

      def choose_api(name)
        choose_from("api", name)
      end

      def choose_calls(from: nil, to: nil)
        fill_in("Minimum", with: from)
        fill_in("Maximum", with: to)
        self
      end

      def reset_filters
        find(".d-filter-controls__inputs .d-filter-controls__reset").click
        self
      end

      def open_shared_filters
        visit(page.current_url)
        self
      end

      def open_customer(name)
        find(".apim-customers").click_button(name)
        self
      end

      # Everyone who's listed
      def invite_customers
        find(INVITE_ALL).click
        self
      end

      # Everyone who's listed
      def contact_customers
        find(".apim-customers__contact").click
        self
      end

      # Everyone who's listed
      def ask_if_needed
        find(ASK_IF_NEEDED).click
        self
      end

      # Everyone who's listed
      def ask_to_replace
        find(".apim-customers__ask-to-replace").click
        self
      end

      # Every key that's listed
      def replace_unused_keys
        find(".apim-customers__replace-unused").click
        self
      end

      # Every key that's listed
      def turn_off_keys
        find(".apim-customers__retire").click
        self
      end

      def edit_plan(name)
        find(".apim-plan-table").click_button("Edit #{name}")
        self
      end

      def has_notification?(customer, text)
        has_css?(notification, text: /#{Regexp.escape(customer)}.*#{Regexp.escape(text)}/m)
      end

      def has_link_in_sidebar?
        has_css?(".sidebar-section-link.active", text: I18n.t("js.discourse_apim.dashboard.title"))
      end

      # Only this one
      def has_customer_needing_attention?(name)
        has_css?(ATTENTION, count: 1, text: name)
      end

      def has_error?(text)
        has_css?(ERROR, text: text)
      end

      def has_no_error?
        has_css?(CUSTOMER) && has_no_css?(ERROR)
      end

      def has_explanation?(text)
        has_css?(".apim-dashboard .apim-note", text: text)
      end

      # Just their names and status
      def has_no_figures?
        has_css?(".apim-customers thead th", count: 2) &&
          has_no_css?(".apim-figure, .apim-attention, .apim-chart")
      end

      def has_no_way_to_edit_plans?
        has_css?(".apim-plan-table tr") && has_no_css?(".apim-plan-table .btn")
      end

      def has_plan?(name, text)
        has_css?(".apim-plan-table tr", text: /#{Regexp.escape(name)}.*#{Regexp.escape(text)}/m)
      end

      def has_customer?(name, text = nil)
        has_css?(CUSTOMER, text: /#{Regexp.escape(name)}.*#{text}/m)
      end

      def has_no_customer?(name)
        has_no_css?(CUSTOMER, text: name)
      end

      # Only these, in this order
      def has_customers?(*names)
        has_css?(CUSTOMER, count: names.size) &&
          names
            .each
            .with_index(1)
            .all? { |name, position| has_css?("#{CUSTOMER}:nth-child(#{position})", text: name) }
      end

      def has_no_customers?
        has_css?(".apim-customers", text: "No customers match.") && has_no_css?(CUSTOMER)
      end

      # What it says about a key that's been pasted in
      def has_answer?(text)
        has_css?(".apim-key-search", text: text)
      end

      def has_no_answer?
        has_no_css?(".apim-key-search")
      end

      def has_way_to_invite_customers?
        has_css?(CUSTOMER) && has_css?(INVITE_ALL)
      end

      def has_no_way_to_invite_customers?
        has_css?(CUSTOMER) && has_no_css?(INVITE_ALL)
      end

      def has_way_to_ask_if_needed?
        has_css?(CUSTOMER) && has_css?(ASK_IF_NEEDED)
      end

      def has_no_way_to_ask_if_needed?
        has_css?(CUSTOMER) && has_no_css?(ASK_IF_NEEDED)
      end

      def has_no_choice_of_api?
        has_css?(dropdown("plan")) && has_no_css?(dropdown("api"))
      end

      # Only these. They're added a moment after the last change.
      def has_filters_in_address?(*names)
        has_current_path?(/\?#{names.map { |name| "#{name}=[^&]+" }.join("&")}\z/)
      end

      def has_download_of_everyone?
        has_css?("a[href$='#{DOWNLOAD}']")
      end

      def has_download_of?(*keys)
        has_css?("a[href$='#{DOWNLOAD}?ids=#{keys.map(&:id).join(",")}']")
      end

      private

      def notification
        ".user-menu .discourse-apim-alert a"
      end

      def dropdown(name)
        ".apim-customers [data-dropdown-key='#{name}']"
      end

      def choose_from(name, option)
        find(dropdown(name)).select(option)
        self
      end
    end
  end
end
