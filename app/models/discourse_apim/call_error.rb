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

# == Schema Information
#
# Table name: discourse_apim_call_errors
#
#  id                 :bigint           not null, primary key
#  calls              :integer          not null
#  code               :integer          not null
#  last_at            :datetime         not null
#  reason             :string           default(""), not null
#  starts_at          :datetime         not null
#  api_azure_id       :string           default(""), not null
#  key_id             :bigint           not null
#  operation_azure_id :string           default(""), not null
#
# Indexes
#
#  idx_discourse_apim_call_errors_unique          (key_id,starts_at,api_azure_id,operation_azure_id,code,reason) UNIQUE
#  index_discourse_apim_call_errors_on_starts_at  (starts_at)
#
