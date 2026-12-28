# frozen_string_literal: true

module DiscourseApim
  class CustomerKeySerializer < ApplicationSerializer
    attributes :id,
               :name,
               :reference,
               :title,
               :customer,
               :owner,
               :invited,
               :invite_email,
               :unused,
               :state,
               :replacing_since,
               :replaced_at,
               :can_ask_to_replace,
               :azure_name,
               :azure_email,
               :contact,
               :label,
               :organisation,
               :name_from_team,
               :purpose,
               :arrangement,
               :plan_agreed,
               :status,
               :needs_attention,
               :problem,
               :leaked,
               :guide_calls_per_month,
               :plan_id,
               :calls,
               :previous_calls,
               :rejected,
               :average_ms,
               :known_from,
               :last_called_at,
               :created_at

    has_one :allowance, serializer: AllowanceSerializer, embed: :objects
    has_one :idle_check, serializer: IdleCheckSerializer, embed: :objects
    has_one :notice, serializer: OwnerNoticeSerializer, embed: :objects
    has_one :plan_request, serializer: PlanRequestSerializer, embed: :objects

    delegate :key, :stats, to: :object, private: true

    def reference
      key.azure_id
    end

    def include_title?
      object.title.present?
    end

    def owner
      return if !key.owner

      {
        name: key.group&.name || key.user.username,
        is_group: key.group.present?,
        only_team: object.only_team?,
        path: DiscourseApim.owner_path(key.owner),
      }
    end

    # Whoever will own it once they've joined
    def invited
      { email: key.invited_email, at: key.invited_at } if object.invited?
    end

    def can_ask_to_replace
      object.can_ask_to_replace?
    end

    def include_can_ask_to_replace?
      scope.can_message_apim_customers?
    end

    def azure_name
      key.azure_user_name
    end

    def azure_email
      key.azure_contact
    end

    def label
      key.display_name
    end

    def plan_agreed
      key.plan&.agreed
    end

    def plan_id
      key.plan&.id
    end

    def needs_attention
      stats.needs_attention?
    end

    def known_from
      stats.known_from&.to_date
    end

    def created_at
      key.azure_created_at
    end
  end
end
