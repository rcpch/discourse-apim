# frozen_string_literal: true

module DiscourseApim
  class FirstCallSerializer < ApplicationSerializer
    attributes :message_bus_last_id

    has_one :api, serializer: BasicApiSerializer, embed: :objects
    has_one :endpoint, serializer: OperationSerializer, embed: :objects
  end
end
