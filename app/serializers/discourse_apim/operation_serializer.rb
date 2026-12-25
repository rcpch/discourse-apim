# frozen_string_literal: true

module DiscourseApim
  # Everything someone needs to send a request to an endpoint
  class OperationSerializer < BasicOperationSerializer
    attributes :wildcard, :parameters, :request_body, :example, :made_up, :customised, :try_it

    delegate :example, :try_it, to: :operation

    def wildcard
      operation.wildcard?
    end

    def parameters
      operation.inputs
    end

    def request_body
      operation.request_body&.except("example", "made_up")
    end

    def made_up
      operation.made_up?
    end

    def customised
      operation.custom_example.present?
    end
  end
end
