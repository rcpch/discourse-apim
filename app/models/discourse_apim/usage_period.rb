# frozen_string_literal: true

module DiscourseApim
  # A calendar month, or the twelve that make up a year. The site's settings say which month its
  # years start in.
  class UsagePeriod
    MONTHS_IN_YEAR = 12

    attr_reader :starts_on

    alias read_attribute_for_serialization public_send

    class << self
      # Every year there are figures for, with the latest first
      def years
        known_from = Sync.known_from&.to_date
        first, last = [known_from || Date.current, Date.current].map { |date| year_of(date) }

        last
          .downto(first)
          .map { |year| new(Date.new(year, first_month), length: MONTHS_IN_YEAR, known_from:) }
      end

      # The ID is like 2026 for a year, or 2026-11 for a month. nil if there are no figures for it.
      def find(id)
        years.flat_map { |year| [year, *year.known_months] }.find { |period| period.id == id }
      end

      private

      # The one it started in
      def year_of(date)
        date.month < first_month ? date.year - 1 : date.year
      end

      def first_month
        SiteSetting.discourse_apim_year_start_month
      end
    end

    # known_from is when our figures start, or nil if there aren't any
    def initialize(starts_on, length:, known_from:)
      @starts_on = starts_on
      @length = length
      @known_from = known_from
    end

    def id
      starts_on.strftime(year? ? "%Y" : "%Y-%m")
    end

    # Such as November 2026, or 2026/27 for a year that ends in the next one
    def name
      name = year? ? year_name : I18n.l(starts_on, format: "%B %Y")
      so_far? ? I18n.t("discourse_apim.so_far", period: name) : name
    end

    def ends_on
      starts_on.next_month(@length) - 1
    end

    def year?
      @length == MONTHS_IN_YEAR
    end

    def so_far?
      ends_on >= Date.current
    end

    # The part of it that's happened
    def days
      starts_on..[ends_on, Date.current].min
    end

    def months
      Array.new(@length) do |number|
        self.class.new(starts_on.next_month(number), length: 1, known_from: @known_from)
      end
    end

    def known_months
      months.select(&:known?)
    end

    # Whether there are figures for any of it
    def known?
      @known_from.present? && starts_on <= Date.current && ends_on >= @known_from
    end

    private

    def year_name
      ends_on.year == starts_on.year ? id : "#{id}/#{ends_on.strftime("%y")}"
    end
  end
end
