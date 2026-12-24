# frozen_string_literal: true

module DiscourseApim
  # One owner's usage over a period, for the report emails
  class Report
    Line =
      Struct.new(:key, :calls, :rejected, :previous_calls, :allowance, :status, keyword_init: true)

    attr_reader :owner, :frequency, :period, :lines

    def initialize(owner, frequency, period = TimeWindows.latest(frequency))
      @owner = owner
      @frequency = frequency
      @period = period
      @previous = TimeWindows.previous(frequency, period)
      @lines = build_lines
    end

    def calls
      lines.sum(&:calls)
    end

    # nil if Azure's figures don't go back that far
    def previous_calls
      lines.sum(&:previous_calls) if lines.all?(&:previous_calls)
    end

    def rejected
      lines.sum(&:rejected)
    end

    def attention
      lines.select { |line| Health::NEEDS_ATTENTION.include?(line.status) }
    end

    private

    def build_lines
      keys = Key.owned_by(owner).includes(:plan, :api).to_a
      stats = Health.for(keys)
      allowances = allowances(keys, stats)
      now = sums(keys, period)
      before = sums(keys, @previous) if Sync.known?(@previous.from.in_time_zone("UTC"))

      keys
        .map do |key|
          calls, rejected = now[key.id] || [0, 0]
          Line.new(
            key: key,
            calls: calls,
            rejected: rejected,
            previous_calls: before && before[key.id]&.first.to_i,
            allowance: allowances[key.id],
            status: stats[key.id].status,
          )
        end
        .select { |line| line.calls > 0 || line.previous_calls.to_i > 0 }
        .sort_by { |line| -line.calls }
    end

    # A monthly report comes at the start of the next month, so compare a guide with
    # the month it's about. A limit that blocks calls matters more now than then.
    def allowances(keys, stats)
      current = stats.transform_values(&:allowance)
      return current if frequency != "monthly"

      guides = keys.select { |key| current[key.id] && !current[key.id].enforced }
      current.merge(Allowance.for(guides, now: period.to.in_time_zone("UTC").end_of_day))
    end

    def sums(keys, dates)
      Usage
        .daily
        .between(dates.from.in_time_zone("UTC"), (dates.to + 1).in_time_zone("UTC"))
        .where(key_id: keys.map(&:id))
        .group(:key_id)
        .pluck(:key_id, Arel.sql("SUM(#{Usage::TOTAL})"), Arel.sql("SUM(#{Usage::REJECTED})"))
        .to_h { |id, calls, rejected| [id, [calls, rejected]] }
    end
  end
end
