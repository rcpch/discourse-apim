# frozen_string_literal: true

module DiscourseApim
  # What someone needs to know to connect to an API
  class BasicApiSerializer < ApplicationSerializer
    attributes :id, :name, :path, :base_url, :key_header, :version_header, :version_query

    delegate :name, :base_url, :key_header, :version_header, :version_query, to: :api

    def id
      api.azure_id
    end

    def path
      DiscourseApim.reference_path(api.azure_id)
    end

    private

    def api
      object
    end
  end
end
