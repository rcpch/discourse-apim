# frozen_string_literal: true

module DiscourseApim
  # Successful calls with each key by month and year, for whoever pays for them to check or plan
  # ahead
  class YearlyUsage
    Year =
      Struct.new(:period, :months, keyword_init: true) do
        alias_method :read_attribute_for_serialization, :public_send
        delegate :name, :starts_on, to: :period

        def calls
          months.sum(&:to_i)
        end
      end

    def initialize(keys)
      @keys = keys
    end

    # The latest year first. Months before the key's first call, or still to come, are nil.
    def for(key)
      calls = by_key[key.id]
      return [] if !calls

      first = calls.keys.min
      years.filter_map do |year|
        next if year.ends_on < first

        months =
          year.months.map do |month|
            calls[month.starts_on].to_i if month.known? && month.starts_on >= first
          end
        Year.new(period: year, months: months)
      end
    end

    private

    def years
      @years ||= UsagePeriod.years
    end

    # { key id => { first of the month => calls } }
    def by_key
      @by_key ||=
        Usage
          .daily
          .where(key_id: @keys, success: 1..)
          .successful_by_month
          .each_with_object({}) { |((id, month), calls), sums| (sums[id] ||= {})[month] = calls }
    end
  end
end
