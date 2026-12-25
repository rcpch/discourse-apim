# frozen_string_literal: true

module DiscourseApim
  class ApiHealthSerializer < ApplicationSerializer
    CHART_DAYS = 90

    attributes :id,
               :name,
               :path,
               :status,
               :since,
               :calls,
               :failed,
               :slow,
               :average_ms,
               :usual_ms,
               :days

    delegate :calls, :failed, :slow, :average_ms, to: :recent

    def id
      object.api.azure_id
    end

    def name
      object.api.name
    end

    def path
      DiscourseApim.reference_path(id)
    end

    # When the problem it has now started
    def since
      object.problem&.from
    end

    # One for each day of the chart, or nil if there weren't any calls
    def days
      dates = (CHART_DAYS - 1).days.ago.to_date..Date.current
      used = object.days(dates.first).index_by(&:date)

      dates.map { |date| used[date]&.then { |day| describe(day) } }
    end

    private

    def recent
      object.recent
    end

    def describe(day)
      problem = object.problems.find { |problem| problem.dates.cover?(day.date) }
      { average_ms: day.average_ms&.round, problem: problem&.kind }
    end
  end
end
