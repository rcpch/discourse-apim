# frozen_string_literal: true

module DiscourseApim
  # An organisation's keys, with the one it uses most first
  class Organisation
    attr_reader :name, :keys

    def initialize(name, keys, domains)
      @name = name
      @keys = keys
      @domains = domains
    end

    # Where there can only be one of something, it's from this one
    def busiest
      keys.first
    end

    # They're paying if any of their keys is paid for
    def agreed_key
      keys.find { |key| key.active? && key.agreed == "paying" } || busiest
    end

    # nil if we only know a colleague's
    def contact
      keys.filter_map { |key| @domains.contact_for(key) }.first
    end

    # What to call each of these keys, by ID, if there are several
    def titles(keys)
      return {} if keys.one?

      same = keys.map(&:customer).tally
      keys.to_h do |key|
        [key.id, same[key.customer] > 1 ? Joining.bracketed(key.customer, key.name) : key.customer]
      end
    end
  end
end
