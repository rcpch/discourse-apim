# frozen_string_literal: true

module DiscourseApim
  # Your team asking whether a key's still needed, and what came of it
  class IdleCheckSerializer < ApplicationSerializer
    attributes :state, :due_on, :created_at, :resolved_at, :username

    # nil if it doesn't matter any more, such as when somebody's used the key since
    def state
      return object.overdue? ? "overdue" : "waiting" if object.waiting?
      return "turned_off" if object.turned_off?
      "kept" if object.kept?
    end

    def username
      object.user&.username
    end

    # Customers hear from the team, rather than from one of them
    def include_username?
      scope.can_see_apim_dashboard?
    end
  end
end
