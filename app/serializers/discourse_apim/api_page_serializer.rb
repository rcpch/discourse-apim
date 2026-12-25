# frozen_string_literal: true

module DiscourseApim
  class ApiPageSerializer < BasicApiSerializer
    attributes :description, :document_path, :sign_up_path, :assistant_address, :settings

    has_many :endpoints, serializer: BasicOperationSerializer, embed: :objects
    has_many :keys, serializer: UsableKeySerializer, embed: :objects
    has_one :first, serializer: OperationSerializer, embed: :objects

    delegate :description, to: :api
    delegate :sign_up_path, to: :object

    def document_path
      return if !Definition.exists?(api_azure_id: api.azure_id)
      "/apim/openapi.json?#{{ api: api.azure_id }.to_query}"
    end

    def assistant_address
      McpTools.address_for(scope.user, McpTools::GetApi)
    end

    def endpoints
      api.operations
    end

    # The one to start with
    def first
      api.first_operation
    end

    def settings
      {
        listed: api.listed,
        on_offer: Api.on_offer.include?(api.azure_id),
        first_endpoint: api.first_operation_azure_id,
      }
    end

    def include_settings?
      scope.is_admin?
    end

    private

    def api
      object.api
    end
  end
end
