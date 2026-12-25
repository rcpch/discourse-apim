# frozen_string_literal: true

module DiscourseApim
  class FollowUpSerializer < ApplicationSerializer
    attributes :kind, :reasons, :suggestion, :draft, :can_message, :email, :hidden_until

    has_one :key, serializer: CustomerKeySerializer, embed: :objects
    has_many :others, serializer: CustomerKeySerializer, embed: :objects
    has_one :note, serializer: NoteSerializer, embed: :objects
    has_one :message, serializer: NoteSerializer, embed: :objects
  end
end
