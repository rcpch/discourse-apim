# frozen_string_literal: true

module DiscourseApim
  # What someone needs to know to choose a plan
  class PlanSerializer < ApplicationSerializer
    attributes :id,
               :name,
               :description,
               :apis,
               :quota_calls,
               :quota_seconds,
               :quota_tracked,
               :guide_calls_per_month,
               :rate_calls,
               :rate_seconds

    def id
      object.azure_id
    end

    def apis
      object.api_names
    end

    def quota_tracked
      object.quota_tracked?
    end
  end
end
