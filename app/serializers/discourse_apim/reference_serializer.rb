# frozen_string_literal: true

module DiscourseApim
  class ReferenceSerializer < ApplicationSerializer
    attributes :apis

    def apis
      object.apis.map do |api|
        ApiSummarySerializer.new(api, scope:, reference: object, root: false).as_json
      end
    end
  end
end
