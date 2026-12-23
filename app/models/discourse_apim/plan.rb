# frozen_string_literal: true

module DiscourseApim
  # An Azure APIM product
  class Plan < ActiveRecord::Base
    self.table_name = "discourse_apim_plans"

    validates :guide_calls_per_month, numericality: { greater_than: 0 }, allow_nil: true

    scope :offered, -> { where(published: true, hidden: false) }

    def api_names
      Api.where(azure_id: api_ids).order(:name).pluck(:name)
    end
  end
end
