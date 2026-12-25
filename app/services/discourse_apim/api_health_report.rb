# frozen_string_literal: true

module DiscourseApim
  # How each API that's been used in the last year is doing, and has been, for your team
  class ApiHealthReport
    alias read_attribute_for_serialization public_send

    def ready
      Sync.last_synced_at.present?
    end

    # Set if there's less than a year of figures
    def known_from
      first = ApiUsage.minimum(:date)
      first if first&.after?(ApiHealth.first_day)
    end

    # Azure's reports don't say, so it depends where the last few days' figures came from
    def failures_known
      apis.all? { |health| health.recent.failed }
    end

    # Any with a problem first, then the ones with the most calls
    def apis
      @apis ||=
        ApiHealth
          .for(Api.all)
          .values
          .select(&:used?)
          .sort_by { |health| [health.problem ? 0 : 1, -health.recent.calls] }
    end

    # The latest first, starting with any that are still going on
    def problems
      apis
        .flat_map(&:problems)
        .sort_by { |problem| [problem.current? ? 1 : 0, problem.from] }
        .reverse
    end

    def csv_rows
      header = %w[date api all_calls api_failed slow average_ms]

      apis
        .flat_map { |health| health.days(ApiHealth.first_day).map { |day| csv_row(health, day) } }
        .unshift(header.map { |name| I18n.t("discourse_apim.csv.#{name}") })
    end

    private

    def csv_row(health, day)
      [day.date, health.api.name, day.calls, day.failed, day.slow, day.average_ms&.round]
    end
  end
end
