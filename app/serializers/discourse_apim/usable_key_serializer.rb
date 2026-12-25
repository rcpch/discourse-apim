# frozen_string_literal: true

module DiscourseApim
  # One of someone's keys, for them to choose from
  class UsableKeySerializer < ApplicationSerializer
    attributes :id, :name, :group

    def group
      DiscourseApim.owner_name(object.group) if object.group
    end
  end
end
