# frozen_string_literal: true

module DiscourseApim
  # The API reference, as one person sees it
  class Reference
    FirstCall =
      Struct.new(:api, :endpoint, :message_bus_last_id, keyword_init: true) do
        alias_method :read_attribute_for_serialization, :public_send
      end

    alias read_attribute_for_serialization public_send

    def initialize(guardian)
      @guardian = guardian
    end

    def apis
      visible.order(:name)
    end

    def endpoint_count(api)
      @endpoint_counts ||= Operation.group(:api_azure_id).count
      @endpoint_counts[api.azure_id].to_i
    end

    # Admins see all of them, so might not realise that others can't
    def restricted?(api)
      @listed ||= Api.listed.pluck(:azure_id)
      @guardian.is_admin? && @listed.exclude?(api.azure_id)
    end

    def api(id)
      ReferencePage.new(@guardian, find_api(id))
    end

    def endpoint(api_id, id)
      api = find_api(api_id)
      ReferencePage.new(@guardian, api, api.operations.find_by!(azure_id: id))
    end

    # Something to send with a new key. nil if we don't know of anything.
    def first_call(key)
      apis = Api.where(azure_id: key.api_ids).order(:name)
      api, endpoint = apis.lazy.map { |api| [api, api.first_operation] }.find(&:last)
      return if !endpoint

      FirstCall.new(api:, endpoint:, message_bus_last_id: MessageBus.last_id(key.channel))
    end

    # For importing into other tools, with the address people here should use
    def document(id)
      api = find_api(id)
      stored = Definition.find_by!(api_azure_id: api.azure_id)
      JSON.parse(stored.document).merge("servers" => [{ "url" => api.base_url }])
    end

    private

    def visible
      Api.visible_to(@guardian)
    end

    def find_api(id)
      visible.find_by!(azure_id: id.to_s)
    end
  end
end
