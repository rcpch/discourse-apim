# frozen_string_literal: true

module DiscourseApim
  class UsageYearSerializer < UsagePeriodSerializer
    has_many :months, serializer: UsagePeriodSerializer, embed: :objects

    # Latest first, like the years
    def months
      object.known_months.reverse
    end
  end
end
