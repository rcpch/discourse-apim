# frozen_string_literal: true

module DiscourseApim
  # What customers can know about a problem with an API they use, which doesn't include how much
  # anyone else uses it
  class ApiProblemSerializer < ApplicationSerializer
    attributes :api, :kind, :from, :failed_share, :average_ms, :usual_ms, :to_blame

    def api
      object.api.name
    end

    def include_failed_share?
      object.failing?
    end

    # For the key they're looking at
    def to_blame
      object.to_blame_for?(@options[:key])
    end

    def include_to_blame?
      @options[:key].present?
    end
  end
end
