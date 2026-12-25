# frozen_string_literal: true

module DiscourseApim
  # Calls to one API in one UTC day. There's no row if there were none. Unlike in usage by key,
  # "failed" here includes callers who gave up waiting for an answer.
  class ApiUsage < ActiveRecord::Base
    self.table_name = "discourse_apim_api_usages"

    # Any fewer than this in a day can't tell you much
    MIN_CALLS = 20

    MIN_FAILED = 20
    FAILED_SHARE = 1 / 20r
    # Without this, one customer's own trouble could make an API that lots of people use look
    # broken
    FAILED_KEYS_SHARE = 1 / 5r

    # Several days together. "failed" and "slow" are nil if we don't know them for every day.
    Total = Struct.new(:calls, :failed, :slow, :average_ms)

    def self.total(days)
      timed = days.select(&:average_ms)
      calls = timed.sum(&:calls)

      Total.new(
        days.sum(&:calls),
        *%i[failed slow].map { |name| days.sum(&name) if days.all?(&name) },
        (timed.sum { |day| day.average_ms * day.calls } / calls if calls > 0),
      )
    end

    def enough_calls?
      calls >= MIN_CALLS && average_ms.present?
    end

    def failing?
      failed.to_i >= MIN_FAILED && failed >= calls * FAILED_SHARE &&
        keys_failed >= keys_used * FAILED_KEYS_SHARE
    end
  end
end
