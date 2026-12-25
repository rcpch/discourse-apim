# frozen_string_literal: true

module DiscourseApim
  class BaseController < ::ApplicationController
    requires_plugin PLUGIN_NAME

    before_action :ensure_logged_in
    before_action :ensure_configured

    rescue_from AzureApim::Error do |error|
      Rails.logger.error("discourse-apim: #{error.message}")
      render_json_error(I18n.t("discourse_apim.errors.azure"), status: 502)
    end

    private

    def ensure_configured
      raise Discourse::NotFound if !DiscourseApim.configured?
    end

    def ensure_can_see_dashboard
      raise Discourse::NotFound if !guardian.can_see_apim_dashboard?
    end

    def find_owner
      owner =
        if params[:group_name].present?
          Group.find_by("LOWER(name) = ?", params[:group_name].to_s.downcase)
        elsif params[:username].present?
          User.find_by_username(params[:username].to_s)
        end
      raise Discourse::NotFound if !guardian.can_see_apim_owner?(owner)

      owner
    end

    # Takes the name of one of our own errors, some text or whatever has the errors. These appear
    # beside what somebody's typed, so they don't need "An error occurred" as well.
    def render_problem(problem)
      problem = I18n.t("discourse_apim.errors.#{problem}") if problem.is_a?(Symbol)
      render_json_error(problem, skip_error_prefix: true)
    end

    def audit(action, key, details = {})
      AuditLog.record(action, key, by: current_user, **details)
    end

    def limit(name, most, period, user: current_user)
      RateLimiter.new(user, "apim-#{name}", most, period).performed!
    end

    def send_csv(filename, rows, dated: true)
      # Spreadsheets run cells starting with these as formulas
      safe =
        rows.map do |row|
          row.map { |cell| cell.is_a?(String) && cell.match?(/\A[=+\-@\t\r]/) ? "'#{cell}" : cell }
        end
      send_data(
        "\uFEFF" + safe.map { |row| CSV.generate_line(row) }.join,
        type: "text/csv; charset=utf-8",
        filename: "#{[filename, *(Date.today.iso8601 if dated)].join("-")}.csv",
      )
    end
  end
end
