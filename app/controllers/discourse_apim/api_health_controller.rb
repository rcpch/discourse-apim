# frozen_string_literal: true

module DiscourseApim
  # How each API is doing, for anyone who can see the dashboard
  class ApiHealthController < BaseController
    skip_before_action :check_xhr, only: :show
    before_action :ensure_can_see_dashboard

    def show
      report = ApiHealthReport.new

      respond_to do |format|
        format.html { render "default/empty" }
        format.json { render_serialized(report, ApiHealthReportSerializer, root: false) }
        format.csv { send_csv("api-health", report.csv_rows) }
      end
    end
  end
end
