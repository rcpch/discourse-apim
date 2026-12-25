# frozen_string_literal: true

module DiscourseApim
  module McpTools
    class GetApiHealth < TeamTool
      # The latest are the ones that matter
      MOST_PROBLEMS = 50

      IDENTIFIER = "discourse_apim_get_api_health"
      TITLE = "Get API health"
      DESCRIPTION = <<~TEXT.squish
        For the team that runs the APIs. Shows whether each API is failing or slower than usual now,
        how it's done in the last 7 days, and every time in the last year that it was failing or
        slow, with how many customers' keys were affected. If failures_known is false, this site can
        only tell how long calls take.
      TEXT
      INPUT_SCHEMA = Schema.object
      OUTPUT_SCHEMA =
        Schema.object(
          updated_at: UPDATED_AT,
          failures_known: Schema::BOOLEAN,
          apis: Schema::OBJECT_ARRAY,
          problems: Schema::OBJECT_ARRAY,
        )

      def result
        report = ApiHealthReport.new

        {
          updated_at: Sync.last_synced_at,
          failures_known: report.failures_known,
          apis: report.apis.map { |health| describe(health) },
          problems:
            report
              .problems
              .first(MOST_PROBLEMS)
              .map { |problem| ApiProblemDetailsSerializer.new(problem, root: false).as_json },
        }
      end

      private

      def describe(health)
        api = health.api

        {
          id: api.azure_id,
          name: api.name,
          status: health.status,
          since: health.problem&.from,
          last_7_days: {
            **health.recent.to_h,
            average_ms: health.recent.average_ms&.round,
          },
          usual_ms: health.usual_ms&.round,
          url: url(DiscourseApim.reference_path(api.azure_id)),
        }
      end
    end
  end
end
