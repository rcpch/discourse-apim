# frozen_string_literal: true

module DiscourseApim
  class EndpointPageSerializer < OperationSerializer
    attributes :description, :responses, :sign_up_path, :search_path, :can_edit

    has_many :keys, serializer: UsableKeySerializer, embed: :objects
    has_many :topics, serializer: DiscussionSerializer, embed: :objects
    has_one :api, serializer: BasicApiSerializer, embed: :objects

    delegate :description, :responses, to: :operation
    # Rails has routes with these names
    delegate :search_path, :sign_up_path, to: :object

    def can_edit
      scope.is_admin?
    end

    private

    def operation
      object.operation
    end
  end
end
