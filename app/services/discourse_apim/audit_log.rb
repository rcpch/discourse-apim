# frozen_string_literal: true

module DiscourseApim
  # Discourse's staff action log, for anything that affects who can use a key
  class AuditLog
    def self.record(action, key, by:, **details)
      StaffActionLogger.new(by).log_custom(
        "apim_#{action}",
        {
          key: key.azure_id,
          owner: key.group&.name || key.user&.username,
          target_user_id: key.user_id,
          **details,
        }.compact,
      )
    end
  end
end
