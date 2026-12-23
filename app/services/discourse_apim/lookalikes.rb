# frozen_string_literal: true

module DiscourseApim
  # Keys that might be one customer using more than one free allowance. Colleagues often have
  # a key each, and that's fine, so it only counts if between them they've gone over what one
  # key would have allowed.
  class Lookalikes
    LOOK_BACK = 1.year
    # Any less of the limit than this isn't worth having a second key for
    WORTHWHILE = 0.1
    # Someone who's just been blocked might get another key straight away
    SOON_AFTER = 14.days

    Customer =
      Struct.new(
        # The most used first
        :keys,
        :plan,
        # How many successful calls they made between them, up to when
        :calls,
        :until,
        # Why they might be one customer. Each is nil if it isn't the same for all of them.
        :owner,
        :email,
        :name,
        :domain,
        # The least of any two keys' calls that come from the same places, if they all do
        :share,
        # Set if one was made soon after another reached its limit: [later, earlier, days]
        :made_after,
        keyword_init: true,
      )

    # The plan it's on, or was, out of the ones given. We name the keys we make after their
    # plan, so that says which one it was made for if it's since been taken off it.
    def self.made_for(key, plans)
      return(key.plan if plans.include?(key.plan)) if key.plan_azure_id

      plans
        .select { |plan| key.azure_id.start_with?("#{plan.azure_id}-") }
        .max_by { |plan| plan.azure_id.size }
    end

    def initialize(keys, now: Time.now.utc, domains: EmailDomains.new)
      @keys = keys
      @now = now.utc
      @domains = domains
    end

    def customers
      limited_plans = Plan.all.select(&:quota_tracked?)

      @keys
        .select { |key| dodging?(key) }
        .group_by { |key| self.class.made_for(key, limited_plans) }
        .except(nil)
        .flat_map do |plan, keys|
          linked = clusters(keys)
          usage = daily_calls(linked.flatten)
          linked.filter_map { |cluster| describe(cluster, plan, usage) }
        end
    end

    # The two signs that leave no doubt
    def same_person?(key, other)
      %i[owner email].any? do |sign|
        found = send(sign, key)
        found && found == send(sign, other)
      end
    end

    private

    # Not if they're paying, or somebody has already decided what a key without a limit is for
    def dodging?(key)
      return false if %w[paying ours].include?(key.agreed)
      key.plan_azure_id.present? || (!key.arrangement && !key.guide_calls_per_month)
    end

    # { key id => { date => successful calls } }
    def daily_calls(keys)
      Usage
        .daily
        .where(key_id: keys.map(&:id), starts_at: (@now - LOOK_BACK)..)
        .where("success > 0")
        .pluck(:key_id, :starts_at, :success)
        .group_by(&:first)
        .transform_values { |rows| rows.to_h { |_, time, calls| [time.to_date, calls] } }
    end

    # Sets of keys joined by any of the signs, however indirectly
    def clusters(keys)
      by_id = keys.index_by(&:id)
      links = matches.keys.select { |pair| pair.all? { |id| by_id.key?(id) } }
      %i[owner email person organisation].each do |sign|
        same = keys.group_by { |key| send(sign, key) }.except(nil).values
        same.each { |group| links.concat(group.map(&:id).each_cons(2).to_a) }
      end

      linked = Hash.new { |hash, id| hash[id] = Set.new }
      links.each do |a, b|
        linked[a] << b
        linked[b] << a
      end

      seen = Set.new
      linked.keys.filter_map do |id|
        next if seen.include?(id)

        found = [id]
        found.each { |member| found.concat(linked[member].to_a - found) }
        seen.merge(found)
        by_id.values_at(*found)
      end
    end

    def describe(cluster, plan, usage)
      cluster = cluster.select { |key| usage.key?(key.id) }
      calls, last_day, counts = busiest_window(cluster, plan, usage)
      return if !calls

      keys =
        cluster
          .select { |key| counts[key.id] >= plan.quota_calls * WORTHWHILE }
          .sort_by { |key| -usage[key.id].values.sum }

      Customer.new(
        keys: keys,
        plan: plan,
        calls: calls,
        until: last_day,
        owner: same(keys, :owner),
        email: same(keys, :email),
        name: same(keys, :person),
        domain: same(keys, :organisation),
        share: least_shared(keys),
        made_after: made_after_limit(keys),
      )
    end

    def same(keys, sign)
      values = keys.map { |key| send(sign, key) }.uniq
      values.first if values.one?
    end

    def least_shared(keys)
      shares = keys.map(&:id).combination(2).map { |pair| matches[pair.sort] }
      shares.min if shares.all?
    end

    # When they went furthest over what one key allows, with at least two of them being used.
    # Returns the calls between them, the last day, and { key id => calls }.
    def busiest_window(cluster, plan, usage)
      return if cluster.size < 2

      length = (plan.quota_seconds / 1.day.to_f).ceil
      worthwhile = plan.quota_calls * WORTHWHILE
      days =
        cluster
          .flat_map { |key| usage[key.id].map { |date, calls| [date, key.id, calls] } }
          .group_by(&:first)
          .sort
      counts = Hash.new(0)
      leaving = days.each
      busiest = nil

      days.each do |date, rows|
        rows.each { |_, id, calls| counts[id] += calls }
        while leaving.peek.first <= date - length
          leaving.next.last.each { |_, id, calls| counts[id] -= calls }
        end

        total = counts.values.sum
        next if total <= plan.quota_calls || (busiest && total <= busiest.first)
        busiest = [total, date, counts.dup] if counts.values.count { |n| n >= worthwhile } > 1
      end

      busiest
    end

    def made_after_limit(keys)
      blocked =
        CallError
          .where(key_id: keys.map(&:id), reason: "QuotaExceeded")
          .distinct
          .pluck(:key_id, :starts_at)
          .group_by(&:first)

      keys
        .permutation(2)
        .filter_map do |later, earlier|
          made = later.azure_created_at
          next if !made || (earlier.azure_created_at && earlier.azure_created_at > made)

          times = (blocked[earlier.id] || []).map(&:last)
          since = times.select { |time| time <= made && time >= made - SOON_AFTER }.min
          [later, earlier, (made.to_date - since.to_date).to_i] if since
        end
        .min_by(&:last)
    end

    # { [key id, key id] => share of calls from the same places }, with the lower ID first
    def matches
      @matches ||=
        if SiteSetting.discourse_apim_compare_callers
          Match
            .pluck(:key_id, :other_key_id, :share)
            .to_h { |key_id, other_id, share| [[key_id, other_id].sort, share] }
        else
          {}
        end
    end

    # The signs. Each is nil if we can't tell, and none of them count for your own team, who
    # might have made the keys for lots of different customers.

    def owner(key)
      key.owner if !@domains.team_member?(key.user)
    end

    # The same mailbox can be written with a +tag, and Gmail ignores dots
    def email(key)
      UserEmail.normalize(key.azure_contact.to_s.downcase) if !made_by_team?(key)
    end

    def person(key)
      name = key.user&.name.presence || key.azure_user_name
      name.squish.downcase if name.to_s.include?(" ") && !made_by_team?(key)
    end

    def organisation(key)
      @domains.organisation(key.azure_contact) if !made_by_team?(key)
    end

    def made_by_team?(key)
      @domains.team?(key.azure_contact)
    end
  end
end
