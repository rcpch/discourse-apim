# frozen_string_literal: true

module DiscourseApim
  module McpTools
    class GetUsageReport < TeamTool
      IDENTIFIER = "discourse_apim_get_usage_report"
      TITLE = "Get API usage report"
      DESCRIPTION = <<~TEXT.squish
        For the team that runs the APIs. Shows each organisation's successful calls in a month or
        year, which can go on an invoice, with the same time a year before, calls above their guide,
        and who's new or has stopped. Totals are for every customer, not just the ones on this page.
        A null means it's too soon to tell, or there are no figures from back then.
      TEXT
      INPUT_SCHEMA =
        Schema.object(
          optional: %w[period limit offset],
          period: {
            type: "string",
            maxLength: 7,
            description:
              "A month, such as 2026-11, or the year one starts in, such as 2026. This year if left out.",
          },
          **PAGE,
        )
      OUTPUT_SCHEMA =
        Schema.object(
          updated_at: UPDATED_AT,
          period: Schema::STRING,
          known_from: Schema::STRING_OR_NULL,
          totals: Schema::OBJECT,
          months: Schema::OBJECT_ARRAY,
          customers: Schema::OBJECT_ARRAY,
          total_customers: Schema::INTEGER,
          next_offset: Schema::INTEGER_OR_NULL,
        )

      def result
        {
          updated_at: Sync.last_synced_at,
          period: period.name,
          known_from: report.known_from,
          totals: report.totals,
          months: period.year? ? report.monthly_totals : [],
          **page_of(report.organisations),
        }
      end

      private

      def report
        @report ||= UsageReport.new(guardian, period)
      end

      def period
        @period ||= arguments["period"] ? find_period : UsagePeriod.years.first
      end

      def find_period
        UsagePeriod.find(arguments["period"]) ||
          fail_with("period_not_found", years: UsagePeriod.years.map(&:id).join(", "))
      end

      def describe(line)
        {
          name: line.name,
          agreed: line.agreed,
          plans: line.keys.pluck(:name).uniq,
          successful_calls: line.calls,
          successful_calls_year_before: line.previous_calls,
          successful_calls_by_month: report.months.map(&:id).zip(line.months).to_h.compact,
          above_guide: line.above_guide,
          started_on: line.started_on,
          stopped_on: line.stopped_on,
          url: customer_url(line.id),
        }
      end
    end
  end
end
