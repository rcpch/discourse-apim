# frozen_string_literal: true

module DiscourseApim
  # Why calls went wrong, by endpoint and cause, and what to do about each
  class ErrorSummary
    MOST = 25

    def initialize(guardian, from)
      @guardian = guardian
      @from = from.utc.beginning_of_day
    end

    # { key id => problems }
    def by_key(keys)
      totals(keys.map(&:id)).group_by(&:key_id).transform_values { |rows| describe(rows) }
    end

    # For the whole service
    def all
      describe(totals(Key.select(:id)))
    end

    # Set if some causes are missing, as we haven't known them for as long as the usage
    def known_from
      from = Sync.errors_known_from&.to_date
      from if from && from > @from.to_date && from > Sync.known_from.to_date
    end

    private

    def totals(key_ids)
      CallError
        .where(key_id: key_ids, starts_at: @from..)
        .group(:key_id, :api_azure_id, :operation_azure_id, :code, :reason)
        .select(
          :key_id,
          :api_azure_id,
          :operation_azure_id,
          :code,
          :reason,
          "SUM(calls)::bigint AS calls",
          "MAX(last_at) AS last_at",
        )
        .to_a
    end

    # Most common first, except for callers hanging up, which might be on purpose
    def describe(rows)
      operations = operations_for(rows)

      rows
        .group_by do |row|
          cause = CallError.cause(row.code, row.reason)
          [row.api_azure_id, row.operation_azure_id, row.code, cause]
        end
        .map do |(api_id, operation_id, code, cause), group|
          {
            cause: cause,
            code: code.zero? ? nil : code,
            title: I18n.t("discourse_apim.causes.#{cause}.title"),
            advice: I18n.t("discourse_apim.causes.#{cause}.advice"),
            calls: group.sum(&:calls),
            keys: group.map(&:key_id).uniq.size,
            last_at: group.map(&:last_at).max,
            api: apis[api_id]&.name,
            endpoint: operations[[api_id, operation_id]]&.label || operation_id.presence,
            path: path(api_id, operations[[api_id, operation_id]]),
          }
        end
        .sort_by { |problem| [problem[:cause] == "hung_up" ? 1 : 0, -problem[:calls]] }
        .first(MOST)
    end

    def operations_for(rows)
      Operation
        .select(:api_azure_id, :azure_id, :http_method, :path)
        .where(azure_id: rows.map(&:operation_azure_id).uniq)
        .index_by { |operation| [operation.api_azure_id, operation.azure_id] }
    end

    def path(api_id, operation)
      return if !visible.include?(api_id)
      DiscourseApim.reference_path(api_id, operation&.azure_id)
    end

    def apis
      @apis ||= Api.all.index_by(&:azure_id)
    end

    def visible
      @visible ||= Api.visible_to(@guardian).pluck(:azure_id).to_set
    end
  end
end
