# frozen_string_literal: true

module DiscourseApim
  class BasicOperationSerializer < ApplicationSerializer
    attributes :id, :name, :http_method, :url_path, :tag, :deprecated, :path

    delegate :name, :http_method, :tag, :deprecated, to: :operation

    def id
      operation.azure_id
    end

    def include_name?
      operation.name != operation.path
    end

    def url_path
      operation.path
    end

    def include_tag?
      operation.tag.present?
    end

    # Its page here
    def path
      DiscourseApim.reference_path(operation.api_azure_id, operation.azure_id)
    end

    private

    def operation
      object
    end
  end
end
