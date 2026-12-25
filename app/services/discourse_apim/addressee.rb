# frozen_string_literal: true

module DiscourseApim
  # A person or group that your team can message here, and which of their keys it's about
  class Addressee
    alias read_attribute_for_serialization public_send

    attr_reader :owner, :keys

    def initialize(owner, keys)
      @owner = owner
      @keys = keys
    end

    # What Discourse calls them, which is how you address a message
    def name
      owner.is_a?(Group) ? owner.name : owner.username
    end

    def customer
      DiscourseApim.owner_name(owner)
    end

    def compose(title:, message:, from:)
      PostCreator.new(
        from,
        archetype: Archetype.private_message,
        target_usernames: (name if owner.is_a?(User)),
        target_group_names: (name if owner.is_a?(Group)),
        title:,
        raw: message,
      )
    end
  end
end
