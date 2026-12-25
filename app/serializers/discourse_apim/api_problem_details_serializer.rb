# frozen_string_literal: true

module DiscourseApim
  # The rest, for your team
  class ApiProblemDetailsSerializer < ApiProblemSerializer
    attributes :to, :current, :calls, :failed, :keys_failed, :keys_used

    def current
      object.current?
    end
  end
end
