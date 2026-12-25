# frozen_string_literal: true

module DiscourseApim
  class GatewayUrlValidator
    def initialize(opts = {})
      @opts = opts
    end

    # Each API's own path goes on the end, so there can't be anything after this one
    def valid_value?(value)
      return true if value.blank?

      url = URI.parse(value)
      url.is_a?(URI::HTTPS) && url.host.to_s.include?(".") &&
        [url.userinfo, url.query, url.fragment].none?
    rescue URI::Error
      false
    end

    def error_message
      I18n.t("site_settings.errors.discourse_apim_gateway_url")
    end
  end
end
