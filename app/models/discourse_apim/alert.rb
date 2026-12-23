# frozen_string_literal: true

module DiscourseApim
  class Alert < ActiveRecord::Base
    self.table_name = "discourse_apim_alerts"

    LIMIT_KINDS = { "limit_100" => 1.0, "limit_90" => 0.9, "limit_75" => 0.75 }

    # Nothing is blocked at a guide limit, so there's no need to count down to it
    GUIDE_KINDS = LIMIT_KINDS.slice("limit_100")

    def self.limit_kinds(allowance)
      allowance.enforced ? LIMIT_KINDS : GUIDE_KINDS
    end

    belongs_to :key, class_name: "DiscourseApim::Key"

    scope :open, -> { where(resolved_at: nil) }

    # Which wording to use. Passing a guide limit needs different words, as nothing is blocked.
    def wording
      details["enforced"] == false ? "#{kind}_guide" : kind
    end

    # nil if this alert has already been raised for the same period
    def self.raise_once(key, kind, period, details = {})
      transaction(requires_new: true) do
        create!(key: key, kind: kind, period: period, details: details)
      end
    rescue ActiveRecord::RecordNotUnique
      nil
    end
  end
end
