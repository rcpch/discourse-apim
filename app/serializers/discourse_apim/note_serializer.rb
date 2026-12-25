# frozen_string_literal: true

module DiscourseApim
  # Only for your team, as customers never see these
  class NoteSerializer < ApplicationSerializer
    attributes :id, :text, :hide_until, :created_at, :username, :is_message, :path, :can_remove

    def username
      object.user&.username
    end

    def is_message
      object.message?
    end

    # The message itself, which isn't open to the whole team
    def path
      "/t/#{object.topic_id}"
    end

    def include_path?
      object.message? && scope.can_see_private_messages?(object.user_id)
    end

    def can_remove
      object.removable_by?(scope)
    end
  end
end
