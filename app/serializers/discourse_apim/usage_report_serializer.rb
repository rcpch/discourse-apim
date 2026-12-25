# frozen_string_literal: true

module DiscourseApim
  class UsageReportSerializer < ApplicationSerializer
    attributes :ready,
               :synced_at,
               :known_from,
               :can_manage,
               :to_contact,
               :api_problems,
               :totals,
               :monthly_totals,
               :months

    has_one :period, serializer: UsagePeriodSerializer, embed: :objects
    has_many :years, serializer: UsageYearSerializer, embed: :objects
    has_many :organisations, serializer: UsageReportLineSerializer, embed: :objects

    def synced_at
      Sync.last_synced_at
    end

    def can_manage
      scope.can_manage_apim?
    end

    def to_contact
      FollowUps.new(scope).to_contact.size
    end

    def api_problems
      ApiHealth.problem_count
    end

    def months
      object.months.map(&:starts_on)
    end

    def years
      UsagePeriod.years
    end

    # A month doesn't need splitting up
    def include_monthly_totals?
      object.period.year?
    end
  end
end
