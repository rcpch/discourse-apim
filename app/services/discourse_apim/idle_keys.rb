# frozen_string_literal: true

module DiscourseApim
  # Which of these keys nobody's used for a while, and who your team can ask about each
  class IdleKeys
    # Long enough to include anything that's only used once a year
    LONG_UNUSED = 1.year

    # owner is whoever has the keys here. Anybody else is asked by email.
    Holder = Struct.new(:owner, :email, :keys)

    def initialize(keys, domains = EmailDomains.new)
      @keys = keys
      @domains = domains
    end

    # The last time it was used, or else when it was made. nil if it's too soon to ask about it,
    # or it's one of your own.
    def unused_since(key)
      since = key.unused_since(known_from)
      return if !since || since > Health::IDLE_AFTER.ago || !key.active? || key.agreed == "ours"
      since if !key.idle_check&.recent?
    end

    # So nothing should stop working if it's replaced. That can't be undone, so it's for longer
    # than it takes to ask about one. If they've started replacing it themselves, they want it.
    def unused_for_a_year?(key)
      return false if key.replacing_since
      since = unused_since(key)
      since.present? && [since, key.replaced_at].compact.max <= LONG_UNUSED.ago
    end

    # nil if your team can't ask anybody until somebody says who to write to
    def contact_for(key)
      holder = holder(key)
      return holder if holder.nil? || holder.is_a?(String)
      "@#{holder.is_a?(Group) ? holder.name : holder.username}"
    end

    # One for each person or group, however many of the keys are theirs
    def holders
      @holders ||=
        @keys
          .select { |key| unused_since(key) }
          .group_by { |key| holder(key) }
          .except(nil)
          .map do |holder, keys|
            holder.is_a?(String) ? Holder.new(nil, holder, keys) : Holder.new(holder, nil, keys)
          end
    end

    private

    # If only your own team can see it here, a message wouldn't reach the customer
    def holder(key)
      return key.owner if key.owner && !@domains.only_team?(key.owner)
      @domains.contact_for(key)&.downcase
    end

    def known_from
      return @known_from if defined?(@known_from)
      @known_from = Sync.known_from
    end
  end
end
