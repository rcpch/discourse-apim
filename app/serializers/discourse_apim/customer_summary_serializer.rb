# frozen_string_literal: true

module DiscourseApim
  class CustomerSummarySerializer < ApplicationSerializer
    attributes :others, :likely, :can_manage, :usage_known

    has_many :keys, serializer: CustomerKeySerializer, embed: :objects

    def likely
      object.likely?
    end

    def can_manage
      scope.can_manage_apim?
    end

    def usage_known
      Sync.last_synced_at.present?
    end
  end
end
