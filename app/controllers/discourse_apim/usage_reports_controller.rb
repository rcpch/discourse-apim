# frozen_string_literal: true

module DiscourseApim
  # What each customer used in a month or year, for anyone who can see the dashboard
  class UsageReportsController < BaseController
    skip_before_action :check_xhr, only: :show
    before_action :ensure_can_see_dashboard

    def show
      respond_to do |format|
        format.html { render "default/empty" }
        format.json do
          render_serialized(UsageReport.new(guardian, period), UsageReportSerializer, root: false)
        end
        format.csv do
          StaffActionLogger.new(current_user).log_custom("apim_usage_exported", period: period.id)
          send_csv(
            "api-usage-#{period.id}",
            UsageReport.new(guardian, period).csv_rows,
            dated: period.so_far?,
          )
        end
      end
    end

    private

    # The current year unless they've chosen another, or a month
    def period
      @period ||=
        if params[:period].present?
          UsagePeriod.find(params[:period]) || raise(Discourse::NotFound)
        else
          UsagePeriod.years.first
        end
    end
  end
end
