# frozen_string_literal: true

module DiscourseApim
  # Report periods, worked out in the site's chosen timezone
  module TimeWindows
    Period = Struct.new(:key, :from, :to, :due_on, keyword_init: true)

    def self.zone
      ActiveSupport::TimeZone[SiteSetting.discourse_apim_timezone] || ActiveSupport::TimeZone["UTC"]
    end

    def self.today
      zone.today
    end

    # The most recently finished period for a frequency. Dates are inclusive.
    def self.latest(frequency, today: self.today)
      case frequency
      when "daily"
        Period.new(key: (today - 1).iso8601, from: today - 1, to: today - 1, due_on: today)
      when "weekly"
        monday = today.beginning_of_week
        from = monday - 7
        Period.new(key: from.strftime("%G-W%V"), from: from, to: monday - 1, due_on: monday)
      when "monthly"
        from = today.beginning_of_month.prev_month
        due_on = first_weekday(today.beginning_of_month)
        Period.new(key: from.strftime("%Y-%m"), from: from, to: from.end_of_month, due_on: due_on)
      end
    end

    # The one before it, to compare with
    def self.previous(frequency, period)
      case frequency
      when "monthly"
        from = period.from.prev_month
        Period.new(from: from, to: from.end_of_month)
      when "weekly"
        Period.new(from: period.from - 7, to: period.to - 7)
      else
        # the same day last week, as weekends are usually quieter
        Period.new(from: period.from - 7, to: period.to - 7)
      end
    end

    # With the year, unless it's this one
    def self.describe(date)
      I18n.l(date, format: date.year == today.year ? "%-d %B" : "%-d %B %Y")
    end

    # Other than New Year's Day, when nobody wants a report
    def self.first_weekday(date)
      date += 1 while date.on_weekend? || date.yday == 1
      date
    end
  end
end
