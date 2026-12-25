# frozen_string_literal: true

module DiscourseApim
  # Puts keys together by the organisation they're for, so that each is only listed once.
  # Not everyone says which one that is, so it also goes by who has the key.
  class Organisations
    def initialize(domains = EmailDomains.new)
      @domains = domains
    end

    # [[name, keys]]
    def group(keys)
      places = keys.index_with { |key| place(key) }
      given = given_names(places)
      names = places.to_h { |key, place| [key, key.organisation || given[place] || place] }

      keys
        .group_by { |key| fold(names[key]) }
        .values
        .map { |together| [describe(names[together.first], together), together] }
    end

    private

    # What we'd call it if nobody has said. Your team often makes keys for lots of customers
    # with one address, or looks after them all, so that doesn't say who they're for.
    def place(key)
      return DiscourseApim.owner_name(key.group) if key.group

      email = email_for(key)
      @domains.organisation(email) || email || @domains.name_from_team(key) || key.customer
    end

    # Not to be shown to anyone, as it could be the one they use here
    def email_for(key)
      [key.contact, key.azure_contact, key.invited_email, key.user&.email].compact
        .find { |email| !@domains.team?(email) }
        &.downcase
    end

    # If only one name has been typed in for a place, it's probably right for everyone there.
    # Your team's name for a key might only be about that one, so all of them have to have it.
    def given_names(places)
      places
        .group_by(&:last)
        .transform_values do |pairs|
          keys = pairs.map(&:first)
          names = keys.filter_map(&:organisation).presence
          # A group has a name of its own
          names ||= keys.map { |key| @domains.name_from_team(key) if !key.group }
          names.first if names.uniq { |name| fold(name.to_s) }.one?
        end
    end

    # Somebody's name says more than their address does, if they only go by one
    def describe(name, keys)
      return name if name.exclude?("@")

      customers = keys.map(&:customer).uniq
      customers.one? ? customers.first : name
    end

    def fold(name)
      name.squish.downcase
    end
  end
end
