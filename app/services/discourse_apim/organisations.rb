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
    # with one address, so those go by the name each was given in Azure.
    def place(key)
      return DiscourseApim.owner_name(key.group) if key.group

      email = @domains.contact_for(key)&.downcase
      @domains.organisation(email) || email || key.customer
    end

    # If only one name has been given for a place, it's probably right for everyone there
    def given_names(places)
      places
        .select { |key, _| key.organisation }
        .group_by(&:last)
        .transform_values { |pairs| pairs.map { |key, _| key.organisation } }
        .select { |_, names| names.uniq { |name| fold(name) }.one? }
        .transform_values(&:first)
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
