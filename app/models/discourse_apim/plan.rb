# frozen_string_literal: true

module DiscourseApim
  # An Azure APIM product
  class Plan < ActiveRecord::Base
    self.table_name = "discourse_apim_plans"

    validates :guide_calls_per_month,
              numericality: {
                greater_than: 0,
                less_than: 1_000_000_000,
              },
              allow_nil: true
    validates :arrangement, inclusion: { in: Key::ARRANGEMENTS }, allow_nil: true

    scope :offered, -> { where(published: true, hidden: false) }

    # Quotas can also reset every few minutes, or never. We only know how many calls were
    # made each hour, and only for as far back as the logs go, so we don't keep track of
    # those.
    def quota_tracked?
      quota_calls.present? && quota_seconds >= 1.day
    end

    # What people on this plan have agreed to. If they can get a key by themselves, nobody has
    # asked them to pay.
    def agreed
      arrangement || ("free" if self_service && published)
    end

    def api_names
      Api.where(azure_id: api_ids).order(:name).pluck(:name)
    end
  end
end
