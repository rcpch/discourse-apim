# frozen_string_literal: true

module DiscourseApim
  class ClientSecretValidator
    NEEDED_FIRST = %i[discourse_apim_azure_tenant_id discourse_apim_azure_client_id]

    def initialize(opts = {})
      @opts = opts
    end

    def valid_value?(value)
      value.blank? || missing.empty?
    end

    def error_message
      I18n.t(
        "site_settings.errors.discourse_apim_client_secret",
        settings: SiteSettings::LabelFormatter.setting_markers(missing),
      )
    end

    private

    def missing
      NEEDED_FIRST.select { |name| SiteSetting.get(name).blank? }
    end
  end
end
