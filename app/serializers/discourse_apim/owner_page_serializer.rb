# frozen_string_literal: true

module DiscourseApim
  class OwnerPageSerializer < ApplicationSerializer
    attributes :owner, :ready, :synced_at, :out_of_date, :help_group, :assistant_address

    has_many :keys, serializer: OwnedKeySerializer, embed: :objects
    has_many :plans, serializer: PlanSerializer, embed: :objects
    has_one :reports, serializer: OwnerRecipientSerializer, embed: :objects

    def owner
      {
        name: object.group? ? object.owner.name : object.owner.username,
        title: DiscourseApim.owner_name(object.owner),
        is_group: object.group?,
        is_self: object.own?,
        can_manage: object.can_manage?,
      }
    end

    def ready
      Sync.keys_synced_at.present?
    end

    def synced_at
      Sync.last_synced_at
    end

    def out_of_date
      Sync.last_synced_at.present? && Sync.last_synced_at < 2.hours.ago
    end

    # nil unless there's a team to ask, and its settings let this person message it
    def help_group
      team = DiscourseApim.team
      team.name if team && object.member? && scope.can_send_private_message?(team)
    end

    # It would tell anybody else about their own keys, rather than these
    def assistant_address
      McpTools.address_for(scope.user, McpTools::ListKeys) if object.member?
    end
  end
end
