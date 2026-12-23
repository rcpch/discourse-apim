# frozen_string_literal: true

module DiscourseApim
  # Calls by one key to one endpoint that went wrong in the same way on one UTC day. The
  # code is 0 if the caller hung up before the API had answered.
  class CallError < ActiveRecord::Base
    self.table_name = "discourse_apim_call_errors"

    # As far back as the pages go
    RETENTION = 400.days

    # Azure gives these when it turned a call away itself. They say more than the code does.
    REASONS = {
      "QuotaExceeded" => "limit",
      "RateLimitExceeded" => "rate",
      "OperationNotFound" => "address",
      "BackendConnectionFailure" => "unavailable",
      "UpstreamConnectionFailure" => "unavailable",
      "Timeout" => "unavailable",
    }

    CODES = {
      0 => "hung_up",
      400 => "bad_request",
      401 => "not_allowed",
      403 => "not_allowed",
      404 => "not_found",
      405 => "address",
      410 => "gone",
      413 => "too_large",
      415 => "format",
      422 => "invalid",
      429 => "rate",
      502 => "unavailable",
      503 => "unavailable",
      504 => "unavailable",
    }

    belongs_to :key, class_name: "DiscourseApim::Key"

    def self.cause(code, reason)
      return "token" if reason.start_with?("Token", "Jwt")
      return "ip" if reason.start_with?("CallerIp")

      REASONS[reason] || CODES[code] || (code >= 500 ? "fault" : "other")
    end
  end
end
