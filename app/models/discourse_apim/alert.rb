# frozen_string_literal: true

module DiscourseApim
  class Alert < ActiveRecord::Base
    self.table_name = "discourse_apim_alerts"

    LIMIT_KINDS = { "limit_100" => 1.0, "limit_90" => 0.9, "limit_75" => 0.75 }

    # There's no need to count down to a guide limit, as nothing is blocked, or to one that
    # resets every few days
    def self.limit_kinds(allowance)
      count_down = allowance.enforced && !allowance.resets_often?
      count_down ? LIMIT_KINDS : LIMIT_KINDS.slice("limit_100")
    end

    belongs_to :key, class_name: "DiscourseApim::Key"

    scope :open, -> { where(resolved_at: nil) }

    # Which wording to use. Passing a guide limit needs different words, as nothing is blocked.
    # So do a key that people could already have seen, and calls failing because of the API.
    def wording
      return "#{kind}_guide" if details["enforced"] == false
      return "#{kind}_api" if details["api"]
      details["seen"] ? "#{kind}_seen" : kind
    end

    # To whoever the key belongs to, if this site sends alerts
    def deliver
      return if !SiteSetting.discourse_apim_alerts_enabled || !key.owner
      ::Jobs.enqueue(::Jobs::DiscourseApim::SendAlert, alert_id: id)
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

# == Schema Information
#
# Table name: discourse_apim_alerts
#
#  id          :bigint           not null, primary key
#  details     :jsonb            not null
#  kind        :string           not null
#  period      :string           not null
#  resolved_at :datetime
#  created_at  :datetime         not null
#  updated_at  :datetime         not null
#  key_id      :bigint           not null
#
# Indexes
#
#  index_discourse_apim_alerts_on_key_id_and_kind_and_period  (key_id,kind,period) UNIQUE
#
