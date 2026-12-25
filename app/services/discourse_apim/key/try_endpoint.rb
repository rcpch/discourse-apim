# frozen_string_literal: true

module DiscourseApim
  # Makes a real call from a reference page, with somebody's own key
  class Key::TryEndpoint
    include Service::Base

    params do
      attribute :key_id, :integer
      attribute :api, :string
      attribute :endpoint, :string
      attribute :parameters
      attribute :body, :string

      validates :key_id, presence: true
      validates :api, presence: true
      validates :endpoint, presence: true
      validate { errors.add(:parameters, :invalid) if parameters && !parameters.is_a?(Hash) }

      def values
        parameters.to_h.stringify_keys
      end
    end

    model :key
    policy :can_use_key
    policy :key_is_working
    model :operation
    policy :can_try_operation

    model :response, :call_endpoint

    private

    def fetch_key(params:)
      Key.find_by(id: params.key_id)
    end

    def can_use_key(guardian:, key:)
      guardian.can_reveal_apim_key?(key)
    end

    def key_is_working(key:)
      key.active?
    end

    def fetch_operation(params:, key:)
      return if key.api_ids.exclude?(params.api)
      Operation.find_by(api_azure_id: params.api, azure_id: params.endpoint)
    end

    def can_try_operation(guardian:, operation:)
      operation.try_it || guardian.is_admin?
    end

    def call_endpoint(params:, key:, operation:)
      TryIt.new(key, operation, parameters: params.values, body: params.body).run
    end
  end
end
