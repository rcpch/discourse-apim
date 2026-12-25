# frozen_string_literal: true

module DiscourseApim
  # Whether people can try an endpoint, and what its page suggests that they send
  class Operation::Update
    include Service::Base

    params do
      attribute :api, :string
      attribute :endpoint, :string
      attribute :try_it, :boolean
      # Blank goes back to the one from the definition
      attribute :example, :string

      validates :api, presence: true
      validates :endpoint, presence: true
      validates :try_it, inclusion: [true, false], if: -> { provided?(:try_it) }
      validate :example_can_be_read, if: -> { example.present? }

      def choices
        choices = {}
        choices[:try_it] = try_it if provided?(:try_it)
        choices[:custom_example] = custom_example if provided?(:example)
        choices
      end

      private

      def custom_example
        JSON.parse(example).slice("parameters", "body") if example.present?
      end

      def example_can_be_read
        errors.add(:example, :invalid) if !JSON.parse(example).is_a?(Hash)
      rescue JSON::ParserError
        errors.add(:example, :invalid)
      end
    end

    policy :can_change_reference
    model :operation
    step :save_choices
    step :log

    private

    def can_change_reference(guardian:)
      guardian.is_admin?
    end

    def fetch_operation(params:)
      Operation.find_by(api_azure_id: params.api, azure_id: params.endpoint)
    end

    def save_choices(operation:, params:)
      operation.update!(params.choices)
    end

    def log(operation:, guardian:)
      StaffActionLogger.new(guardian.user).log_custom(
        "apim_reference_changed",
        api: operation.api.name,
        endpoint: operation.label,
      )
    end
  end
end
