# frozen_string_literal: true

module DiscourseApim
  # How one API is doing, compared with how it usually does. Some are always slow, so each is
  # only compared with itself.
  class ApiHealth
    USUAL_DAYS = 365
    RECENT_DAYS = 7

    # There's no saying what's usual from any fewer than this
    MIN_DAYS = 28

    # These came from replaying a year of calls to a real service. A slow day or two is normal
    # for some APIs.
    SLOW_MS = 500
    TIMES_SLOWER = 2
    SLOW_DAYS = 3

    alias read_attribute_for_serialization public_send

    attr_reader :api

    # { Azure's ID => how it's doing }
    def self.for(apis, today: Date.current)
      days =
        ApiUsage
          .where(api_azure_id: apis.map(&:azure_id), date: first_day(today)..today)
          .order(:date)
          .group_by(&:api_azure_id)

      apis.to_h { |api| [api.azure_id, new(api, days[api.azure_id] || [], today)] }
    end

    def self.first_day(today = Date.current)
      today - USUAL_DAYS
    end

    # For your team's tabs
    def self.problem_count
      self.for(Api.all).values.count(&:problem)
    end

    # What to tell customers about the APIs that each of these keys can call now, by its ID.
    # Empty if your site doesn't tell them.
    def self.problems_by_key(keys)
      return {} if !SiteSetting.discourse_apim_show_api_problems

      keys = keys.select(&:active?)
      every_api = Api.pluck(:azure_id)
      api_ids = keys.to_h { |key| [key.id, key.api_ids(every_api)] }
      health = self.for(Api.where(azure_id: api_ids.values.flatten))
      api_ids.transform_values { |ids| health.values_at(*ids).compact.filter_map(&:problem) }
    end

    def initialize(api, days, today)
      @api = api
      @days = days
      @today = today
    end

    def used?
      @days.any?
    end

    def status
      return problem.kind if problem
      return "idle" if recent.calls.zero?
      usual_ms && lately?(measured.last) ? "working" : "unknown"
    end

    def problem
      current_problems.first
    end

    # Any it has now. Calls that fail matter more than slow ones.
    def current_problems
      problems.select(&:current?).sort_by { |problem| problem.failing? ? 0 : 1 }
    end

    # Every one in the last year, with the latest first
    def problems
      @problems ||= [
        *runs(measured, &:failing?).map { |days| describe("failing", days, measured) },
        *runs(finished) { |day| slow?(day) }
          .select { |days| days.size >= SLOW_DAYS }
          .map { |days| describe("slow", days, finished) },
      ].sort_by(&:from).reverse
    end

    # Its middle day over the last year, so that it takes months of being slow to count as usual.
    # nil if we can't tell.
    def usual_ms
      return @usual_ms if defined?(@usual_ms)

      times = finished.map(&:average_ms).sort
      @usual_ms = (times[times.size / 2] if times.size >= MIN_DAYS)
    end

    def recent
      @recent ||= total((@today - RECENT_DAYS + 1)..@today)
    end

    def total(dates)
      ApiUsage.total(@days.select { |day| dates.cover?(day.date) })
    end

    def days(from)
      @days.select { |day| day.date >= from }
    end

    private

    def measured
      @measured ||= @days.select(&:enough_calls?)
    end

    # Part of a day can look slow, or not, because of a few calls
    def finished
      @finished ||= measured.reject { |day| day.date == @today }
    end

    def slow?(day)
      usual_ms && day.average_ms >= [SLOW_MS, usual_ms * TIMES_SLOWER].max
    end

    # Each time there were days like that with none between them that weren't
    def runs(days)
      days
        .chunk_while { |day, next_day| yield(day) == yield(next_day) }
        .select { |run| yield(run.first) }
    end

    # It's still going on if no day since has been any better
    def describe(kind, days, all)
      current = days.last == all.last && lately?(days.last)
      ApiProblem.new(api: @api, kind:, days:, current:, usual_ms:)
    end

    def lately?(day)
      day.present? && day.date > @today - RECENT_DAYS
    end
  end
end
