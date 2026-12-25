# frozen_string_literal: true

module DiscourseApim
  # The usage "year" for a subscription runs from the anniversary of when the subscription was
  # created, not the calendar year, eg. a subscription created on 2024-03-15 has usage years
  # 2024-03-15 -> 2025-03-15, 2025-03-15 -> 2026-03-15, etc.
  module SubscriptionYear
    # Returns [start, end] of the subscription year containing `now`
    def self.current_period(created_at:, now: Time.now.utc)
      created_at = created_at.utc

      # Never start before the subscription existed (also handles clock skew/future dates)
      return created_at, created_at + 1.year if now <= created_at

      # Use Rails' calendar arithmetic so anniversaries of 29th February land on 28th February
      # in non-leap years rather than drifting
      years = now.year - created_at.year
      start = created_at + years.years
      start = created_at + (years - 1).years if start > now

      [start, created_at + (start.year - created_at.year + 1).years]
    end
  end
end
