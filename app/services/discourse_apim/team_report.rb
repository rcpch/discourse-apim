# frozen_string_literal: true

module DiscourseApim
  # The whole service over a week or a month, for your team
  class TeamReport
    BIGGEST = 10

    attr_reader :frequency, :period

    def initialize(guardian, frequency, period = TimeWindows.latest(frequency))
      @guardian = guardian
      @frequency = frequency
      @period = period
      @previous = TimeWindows.previous(frequency, period)
    end

    def calls
      now.values.sum(&:first)
    end

    # nil if Azure's figures don't go back that far
    def previous_calls
      before.values.sum(&:first) if previous_known?
    end

    def rejected
      now.values.sum(&:last)
    end

    # How many were used
    def keys
      now.size
    end

    # [[key, calls, calls before]], leaving out your own
    def biggest
      theirs(now.keys)
        .max_by(BIGGEST) { |key| now[key.id].first }
        .map { |key| [key, now[key.id].first, previous_known? ? before[key.id]&.first.to_i : nil] }
    end

    # Ones that have never been used before, as far as we know
    def started
      return [] if !Sync.known?(start(@period) - 90.days)

      used_before = Usage.daily.where(key_id: now.keys, starts_at: ...start(@period))
      theirs(now.keys - used_before.distinct.pluck(:key_id))
    end

    def stopped
      previous_known? ? theirs(before.keys - now.keys) : []
    end

    # [[API, its figures, any problems it had]], with those that had some first
    def apis
      dates = @period.from..@period.to

      ApiHealth
        .for(Api.all)
        .values
        .map do |health|
          problems = health.problems.select { |problem| problem.dates.overlap?(dates) }
          [health.api, health.total(dates), problems]
        end
        .reject { |_, total, _| total.calls.zero? }
        .sort_by { |_, total, problems| [problems.any? ? 0 : 1, -total.calls] }
    end

    # [[key, why]], with whoever matters most first
    def to_contact
      follow_ups.to_contact.map { |key, reasons| [key, follow_ups.describe(reasons.first)] }
    end

    # How many use a lot, when nobody's said what they've agreed to
    def unrecorded
      follow_ups.unrecorded.size
    end

    private

    def follow_ups
      @follow_ups ||= FollowUps.new(@guardian)
    end

    def theirs(ids)
      @all ||= Key.includes(:plan, :api, :user, :group).index_by(&:id)
      @all.values_at(*ids).compact.reject { |key| key.agreed == "ours" }
    end

    # { key id => [calls, rejected] }
    def now
      @now ||= sums(@period)
    end

    def before
      @before ||= sums(@previous)
    end

    def previous_known?
      Sync.known?(start(@previous))
    end

    def start(dates)
      dates.from.in_time_zone("UTC")
    end

    def sums(dates)
      Usage
        .daily
        .between(start(dates), (dates.to + 1).in_time_zone("UTC"))
        .group(:key_id)
        .pluck(:key_id, Arel.sql("SUM(#{Usage::TOTAL})"), Arel.sql("SUM(#{Usage::REJECTED})"))
        .to_h { |id, calls, rejected| [id, [calls, rejected]] }
    end
  end
end
