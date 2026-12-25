# frozen_string_literal: true

module DiscourseApim
  # The report on every customer, for anyone who can see the dashboard
  class CustomerHealthController < BaseController
    skip_before_action :check_xhr, only: %i[page export]
    before_action :ensure_can_see_dashboard

    def page
      render "default/empty"
    end

    def index
      render_serialized(CustomerHealth.new(guardian), CustomerHealthSerializer, root: false)
    end

    def export
      StaffActionLogger.new(current_user).log_custom("apim_customer_health_exported")
      send_csv("customer-health", CustomerHealth.new(guardian).csv_rows)
    end
  end
end
