# frozen_string_literal: true

module DiscourseApim
  class TimezoneSettingValidator
    def initialize(opts = {})
      @opts = opts
    end

    def valid_value?(value)
      ActiveSupport::TimeZone[value.to_s].present?
    end

    def error_message
      I18n.t("site_settings.errors.discourse_apim_timezone")
    end
  end
end
