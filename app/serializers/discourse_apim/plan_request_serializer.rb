# frozen_string_literal: true

module DiscourseApim
  # Somebody waiting to hear whether their key can be moved to a different plan
  class PlanRequestSerializer < ApplicationSerializer
    attributes :plan, :username, :created_at, :reason, :path

    def username
      object.created_by.username
    end

    def include_reason?
      scope.can_see_apim_dashboard?
    end

    # In Discourse's review queue
    def path
      "/review/#{object.id}"
    end

    def include_path?
      object.visible_to?(scope)
    end
  end
end
