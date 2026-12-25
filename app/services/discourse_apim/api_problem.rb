# frozen_string_literal: true

module DiscourseApim
  # A time when an API was slower than usual, or when calls to it were failing
  class ApiProblem
    alias read_attribute_for_serialization public_send

    attr_reader :api, :kind, :usual_ms

    delegate :calls, :failed, :average_ms, to: :total

    def initialize(api:, kind:, days:, current:, usual_ms:)
      @api = api
      @kind = kind
      @days = days
      @current = current
      @usual_ms = usual_ms
    end

    def current?
      @current
    end

    def failing?
      kind == "failing"
    end

    def from
      @days.first.date
    end

    def to
      @days.last.date
    end

    def dates
      from..to
    end

    def failed_share
      failed.fdiv(calls) if failed
    end

    # Whether it's why most of this key's calls have been going wrong, rather than anything its
    # owner has done. Leaves out any where they hung up, as they might have meant to.
    def to_blame_for?(key)
      return false if !failing?

      errors =
        CallError
          .where(key_id: key.id, starts_at: from.in_time_zone("UTC").., code: 1..)
          .group(:api_azure_id, :code)
          .sum(:calls)
      faults = errors.select { |(api_id, code), _| api_id == api.azure_id && code >= 500 }
      faults.any? && faults.values.sum * 2 >= errors.values.sum
    end

    # On the day it affected the most
    def keys_failed
      worst_day.keys_failed
    end

    def keys_used
      worst_day.keys_used
    end

    private

    def total
      @total ||= ApiUsage.total(@days)
    end

    def worst_day
      @worst_day ||= @days.max_by { |day| day.keys_failed.to_i }
    end
  end
end
