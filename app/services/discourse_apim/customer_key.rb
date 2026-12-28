# frozen_string_literal: true

module DiscourseApim
  # A key as your team sees it, with how it's been used lately and what they can do about it
  class CustomerKey
    DETAILS = [
      :plan,
      :api,
      :user,
      :group,
      { open_notices: :user, idle_check: %i[user notice], plan_request: :created_by },
    ]

    alias read_attribute_for_serialization public_send

    attr_reader :key, :stats, :invite_email, :name_from_team, :unused, :title

    delegate :id,
             :name,
             :customer,
             :owner,
             :plan,
             :state,
             :notice,
             :idle_check,
             :plan_request,
             :replacing_since,
             :replaced_at,
             :contact,
             :organisation,
             :purpose,
             :arrangement,
             :guide_calls_per_month,
             :last_called_at,
             to: :key
    delegate :status,
             :problem,
             :leaked,
             :calls,
             :previous_calls,
             :rejected,
             :average_ms,
             :allowance,
             to: :stats

    # Takes keys or their IDs
    def self.for(keys, guardian)
      keys = Key.where(id: keys).includes(*DETAILS).to_a
      stats = Health.for(keys)
      domains = EmailDomains.new
      invitees = Invitees.new(keys, domains)
      idle_keys = IdleKeys.new(keys, domains) if guardian.can_message_apim_customers?

      keys.map { |key| new(key, stats[key.id], domains:, invitees:, idle_keys:) }
    end

    def initialize(key, stats, domains:, invitees:, idle_keys:)
      @key = key
      @stats = stats
      @only_team = key.owner.present? && domains.only_team?(key.owner)
      @name_from_team = domains.name_from_team(key)
      @invited = invitees.waiting?(key)
      @invite_email = invitees.email_for(key)

      # nil unless this person could ask whether it's still needed
      since = idle_keys&.unused_since(key)
      @unused = {
        since:,
        contact: idle_keys.contact_for(key),
        for_a_year: idle_keys.unused_for_a_year?(key),
      } if since
    end

    # Whether nobody else can see it here
    def only_team?
      @only_team
    end

    # Whether whoever has it could be asked to replace it. If they already have been, that's once
    # the date they were given has gone. Anybody who's already started has to finish first, as
    # their new one is the spare, which could've been seen too.
    def can_ask_to_replace?
      key.active? && !key.replacing_since && key.owner.present? && !only_team? &&
        key.agreed != "ours" && (!notice&.replacement_due? || notice.overdue?)
    end

    # Whether somebody will own it once they've joined
    def invited?
      @invited
    end

    # For telling an organisation's keys apart
    def with_title(title)
      dup.tap { |copy| copy.title = title }
    end

    protected

    attr_writer :title
  end
end
