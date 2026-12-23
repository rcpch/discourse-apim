# frozen_string_literal: true

module DiscourseApim
  # Which endpoints each key calls most, whether or not the calls worked
  class EndpointSummary
    MOST = 25

    def initialize(guardian, from)
      @guardian = guardian
      @from = from.utc.beginning_of_day
    end

    # { key id => endpoints }
    def by_key(keys)
      rows =
        EndpointUsage
          .where(key_id: keys.map(&:id), starts_at: @from..)
          .group(:key_id, :api_azure_id, :operation_azure_id)
          .select(:key_id, :api_azure_id, :operation_azure_id, "SUM(calls)::bigint AS calls")
          .to_a
      names = EndpointNames.new(@guardian, rows)

      rows
        .group_by(&:key_id)
        .transform_values do |used|
          used
            .max_by(MOST, &:calls)
            .map do |row|
              { calls: row.calls, **names.describe(row.api_azure_id, row.operation_azure_id) }
            end
        end
    end
  end
end
