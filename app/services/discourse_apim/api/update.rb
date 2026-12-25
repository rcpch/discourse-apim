# frozen_string_literal: true

module DiscourseApim
  # Whether an API is in the reference, and which endpoint its page starts with
  class Api::Update
    include Service::Base

    params do
      attribute :api, :string
      # Blank goes back to following the plans on offer
      attribute :listed, :boolean
      attribute :first_endpoint, :string

      before_validation { self.first_endpoint = first_endpoint.presence }

      validates :api, presence: true

      def choices
        choices = {}
        choices[:listed] = listed if provided?(:listed)
        choices[:first_operation_azure_id] = first_endpoint if provided?(:first_endpoint)
        choices
      end
    end

    policy :can_change_reference
    model :api
    step :save_choices
    step :log

    private

    def can_change_reference(guardian:)
      guardian.is_admin?
    end

    def fetch_api(params:)
      Api.find_by(azure_id: params.api)
    end

    def save_choices(api:, params:)
      api.update!(params.choices)
    end

    def log(api:, guardian:)
      StaffActionLogger.new(guardian.user).log_custom("apim_reference_changed", api: api.name)
    end
  end
end
