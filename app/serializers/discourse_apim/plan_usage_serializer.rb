# frozen_string_literal: true

module DiscourseApim
  # A plan as your team sees it, with how much it's used
  class PlanUsageSerializer < ApplicationSerializer
    attributes :id,
               :name,
               :self_service,
               :published,
               :hidden,
               :requestable,
               :quota_calls,
               :quota_seconds,
               :quota_tracked,
               :guide_calls_per_month,
               :arrangement,
               :agreed,
               :rate_calls,
               :rate_seconds,
               :keys,
               :calls

    delegate :id,
             :name,
             :self_service,
             :published,
             :hidden,
             :requestable,
             :quota_calls,
             :quota_seconds,
             :guide_calls_per_month,
             :arrangement,
             :agreed,
             :rate_calls,
             :rate_seconds,
             to: :plan
    delegate :plan, to: :object, private: true
    delegate :calls, to: :object

    def quota_tracked
      plan.quota_tracked?
    end

    def keys
      object.keys.size
    end
  end
end
