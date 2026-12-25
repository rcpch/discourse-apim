# frozen_string_literal: true

module DiscourseApim
  # How a key's been used over some number of days, and what your team knows about its customer
  class KeyDetails
    alias read_attribute_for_serialization public_send

    attr_reader :key

    def initialize(key, days, guardian)
      @key = key
      @from = (days - 1).days.ago
      @guardian = guardian
    end

    def days
      DailyUsage.new(key).since(@from)
    end

    def years
      YearlyUsage.new([key]).for(key)
    end

    def endpoints
      EndpointSummary.new(@guardian, @from).by_key([key])[key.id] || []
    end

    def problems
      errors.by_key([key])[key.id] || []
    end

    def problems_known_from
      errors.known_from
    end

    def notes
      key.notes.latest_first
    end

    # nil if we only know a colleague's address
    def write_to
      @write_to ||= EmailDomains.new.contact_for(key)
    end

    private

    def errors
      @errors ||= ErrorSummary.new(@guardian, @from)
    end
  end
end
