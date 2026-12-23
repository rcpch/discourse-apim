# frozen_string_literal: true

module DiscourseApim
  # What to call the endpoints in Azure's logs, with a link to each one's page in the reference
  # if this person can see it
  class EndpointNames
    # Takes any rows that say which endpoint they're about
    def initialize(guardian, rows)
      @guardian = guardian
      @operations =
        Operation
          .select(:api_azure_id, :azure_id, :http_method, :path)
          .where(azure_id: rows.map(&:operation_azure_id).uniq)
          .index_by { |operation| [operation.api_azure_id, operation.azure_id] }
    end

    def describe(api_id, operation_id)
      operation = @operations[[api_id, operation_id]]

      {
        api: apis[api_id]&.name,
        endpoint: operation&.label || operation_id.presence,
        path:
          (DiscourseApim.reference_path(api_id, operation&.azure_id) if visible.include?(api_id)),
      }
    end

    private

    def apis
      @apis ||= Api.all.index_by(&:azure_id)
    end

    def visible
      @visible ||= Api.visible_to(@guardian).pluck(:azure_id).to_set
    end
  end
end
