# frozen_string_literal: true

module DiscourseApim
  # Why your team has turned a key off, replaced it or asked for it to be replaced
  class OwnerNoticeSerializer < ApplicationSerializer
    attributes :kind, :reason, :due_on, :overdue, :new_spare, :created_at, :username

    def overdue
      object.overdue?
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
