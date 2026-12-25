# frozen_string_literal: true

module DiscourseApim
  # Without the latest figures, a key could look as if nobody's using it when they are
  class Key::Policy::UsageIsUpToDate < Service::PolicyBase
    def call
      Sync.up_to_date? && !AlertCheck.silent?
    end

    def reason
      I18n.t("discourse_apim.errors.usage_out_of_date")
    end
  end
end
