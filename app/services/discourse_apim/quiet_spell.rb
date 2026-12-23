# frozen_string_literal: true

module DiscourseApim
  # The time since a key's last call, compared with how it's been used lately.
  #
  # Only hours of the week when the key is usually used are counted, so nights and
  # weekends don't matter, and nor do keys that are only used now and then.
  class QuietSpell
    WEEKS = 4
    USUAL_WEEKS = 3
    HOURS_IN_WEEK = 168

    # Chosen by replaying two months of a real service's calls. Any fewer and most
    # alerts were for places that had started work late.
    MISSED_HOURS = 5
    LONGER_THAN_BEFORE = 1.5
    # Always worth mentioning, however irregular the key is
    ALWAYS_MISSED_HOURS = 12

    # calls is { start of hour => number of calls }. Nothing before count_from is held
    # against the key.
    def initialize(calls, now, count_from: nil)
      @calls = calls.transform_keys { |time| time.to_i / 3600 }
      @from = @calls.keys.max + 1
      @count_from = [@from, count_from.to_i / 3600].max
      @to = now.to_i / 3600
      @history = (@from - WEEKS * HOURS_IN_WEEK)...@from
    end

    def started_at
      Time.at(@from * 3600).utc
    end

    def unusual?
      needed = [MISSED_HOURS, (longest_before * LONGER_THAN_BEFORE).floor + 1].max
      missed_hours >= [needed, ALWAYS_MISSED_HOURS].min
    end

    # How many calls there would normally have been by now
    def usual_calls
      weeks =
        (1..WEEKS).map do |week|
          (@from...@to).sum { |hour| @calls[hour - week * HOURS_IN_WEEK].to_i }
        end

      # The median, as one very busy or quiet week shouldn't change it much
      weeks.sort[1, 2].sum / 2
    end

    private

    def missed_hours
      (@count_from...@to).count { |hour| usually_used?(hour) }
    end

    def longest_before
      missed = 0

      @history
        .map do |hour|
          if @calls.key?(hour)
            missed = 0
          elsif usually_used?(hour)
            missed += 1
          else
            missed
          end
        end
        .max
    end

    def usually_used?(hour)
      @usual_hours ||=
        @calls
          .keys
          .select { |used| @history.cover?(used) }
          .map { |used| used % HOURS_IN_WEEK }
          .tally
          .select { |_, weeks| weeks >= USUAL_WEEKS }

      @usual_hours.key?(hour % HOURS_IN_WEEK)
    end
  end
end
