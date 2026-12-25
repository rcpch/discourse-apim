# frozen_string_literal: true

module DiscourseApim
  # What customers can know about a problem with an API they use, which doesn't include how much
  # anyone else uses it
  class ApiProblemSerializer < ApplicationSerializer
    attributes :api, :kind, :from, :failed_share, :average_ms, :usual_ms

    def api
      object.api.name
    end

    def include_failed_share?
      object.failing?
    end
  end
end
