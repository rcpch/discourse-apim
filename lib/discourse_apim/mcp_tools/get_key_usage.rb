# frozen_string_literal: true

module DiscourseApim
  module McpTools
    class GetKeyUsage < Tool
      IDENTIFIER = "discourse_apim_get_key_usage"
      TITLE = "Get API key usage"
      DESCRIPTION = <<~TEXT.squish
        Shows how an API key has been used: calls each day (in UTC), which endpoints they were to,
        and successful calls in each month and year. For calls that went wrong, says why, how to put
        it right and when it last happened, which is useful for finding out why an integration is
        failing. If problems_known_from is null, this site can't tell why. Get key_id from
        discourse_apim_list_keys, or from discourse_apim_list_customers for a customer's key.
      TEXT
      INPUT_SCHEMA =
        Schema.object(
          optional: %w[days],
          key_id: Schema::INTEGER,
          days: {
            type: "integer",
            minimum: 1,
            maximum: 90,
            description: "How many days to go back. 30 if left out.",
          },
        )
      OUTPUT_SCHEMA =
        Schema.object(
          updated_at: UPDATED_AT,
          url: Schema::STRING,
          days: Schema::OBJECT_ARRAY,
          endpoints: Schema::OBJECT_ARRAY,
          problems: Schema::OBJECT_ARRAY,
          problems_known_from: Schema::STRING_OR_NULL,
          years: Schema::OBJECT_ARRAY,
        )

      def result
        key = own_key || customers_key || fail_with("key_not_found")
        from = (arguments.fetch("days", 30) - 1).days.ago
        endpoints = EndpointSummary.new(guardian, from).by_key([key])[key.id] || []
        problems = ErrorSummary.new(guardian, from).by_key([key])[key.id] || []

        {
          updated_at: Sync.last_synced_at,
          url: own_key ? url(DiscourseApim.owner_path(key.owner)) : customer_url(key.id),
          days: DailyUsage.new(key).since(from).map { |day| describe_day(day) },
          endpoints: endpoints.map { |endpoint| with_url(endpoint) },
          problems: problems.map { |problem| with_url(problem.except(:cause, :keys)) },
          problems_known_from: Sync.errors_known_from&.to_date,
          years: YearlyUsage.new([key]).for(key).map { |year| describe_year(year) },
        }
      end

      private

      def own_key
        return @own_key if defined?(@own_key)
        @own_key = Key.held_by(guardian.user).find_by(id: arguments["key_id"])
      end

      # For your team, if they've agreed to let it know about customers
      def customers_key
        return if !guardian.can_see_apim_dashboard?

        request_context.ensure_scopes!(CUSTOMERS_SCOPE)
        Key.find_by(id: arguments["key_id"])
      end

      def describe_day(day)
        { date: day[:date], successful_calls: day[:success], rejected_calls: day[:rejected] }
      end

      def describe_year(year)
        months = year.period.months.map(&:id).zip(year.months).to_h.compact
        { name: year.name, successful_calls: year.calls, successful_calls_by_month: months }
      end
    end
  end
end
