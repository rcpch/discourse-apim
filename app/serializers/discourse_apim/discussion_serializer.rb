# frozen_string_literal: true

module DiscourseApim
  # A topic about an endpoint
  class DiscussionSerializer < ApplicationSerializer
    attributes :title, :path, :replies, :active_at

    def path
      object.relative_url
    end

    def replies
      object.posts_count - 1
    end

    def active_at
      object.bumped_at
    end
  end
end
