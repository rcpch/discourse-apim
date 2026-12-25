# frozen_string_literal: true

module DiscourseApim
  class FollowUpsSerializer < ApplicationSerializer
    attributes :ready, :synced_at, :can_manage, :api_problems, :agreed, :plans_without_limits

    has_many :customers, serializer: FollowUpSerializer, embed: :objects
    has_many :unrecorded, serializer: FollowUpSerializer, embed: :objects
    has_many :hidden, serializer: FollowUpSerializer, embed: :objects

    def ready
      Sync.last_synced_at.present?
    end

    def synced_at
      Sync.last_synced_at
    end

    def can_manage
      scope.can_manage_apim?
    end

    def api_problems
      ApiHealth.problem_count
    end

    def agreed
      object.calls_by_agreement
    end

    # We can't suggest these, as we don't know how much they allow
    def plans_without_limits
      Plan.for_customers.count { |plan| !plan.monthly_calls }
    end

    def customers
      object.details_of(object.to_contact)
    end

    def unrecorded
      object.details_of(object.unrecorded)
    end

    def hidden
      object.details_of(object.hidden)
    end
  end
end
