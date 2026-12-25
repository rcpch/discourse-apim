# frozen_string_literal: true

module DiscourseApim
  class ContactListSerializer < ApplicationSerializer
    attributes :emails, :unreachable

    has_many :addressees, serializer: AddresseeSerializer, embed: :objects
  end
end
