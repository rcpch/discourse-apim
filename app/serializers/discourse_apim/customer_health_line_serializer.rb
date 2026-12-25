# frozen_string_literal: true

module DiscourseApim
  class CustomerHealthLineSerializer < ApplicationSerializer
    attributes(*(CustomerHealth::Line.members - %i[keys note]))

    has_many :keys, serializer: CustomerKeySerializer, embed: :objects
    has_one :note, serializer: NoteSerializer, embed: :objects
  end
end
