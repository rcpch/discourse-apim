# frozen_string_literal: true

module DiscourseApim
  class ApiHealthReportSerializer < ApplicationSerializer
    attributes :ready, :synced_at, :known_from, :failures_known, :to_contact, :api_problems

    has_many :apis, serializer: ApiHealthSerializer, embed: :objects
    has_many :problems, serializer: ApiProblemDetailsSerializer, embed: :objects

    def synced_at
      Sync.last_synced_at
    end

    def to_contact
      FollowUps.new(scope).to_contact.size
    end

    # How many have one now
    def api_problems
      object.apis.count(&:problem)
    end
  end
end
