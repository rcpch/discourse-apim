# frozen_string_literal: true

module DiscourseApim
  class CustomerHealthSerializer < ApplicationSerializer
    attributes :ready,
               :synced_at,
               :known_from,
               :can_manage,
               :to_contact,
               :api_problems,
               :limits_from,
               :months,
               :unused

    has_many :organisations, serializer: CustomerHealthLineSerializer, embed: :objects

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
  end
end
