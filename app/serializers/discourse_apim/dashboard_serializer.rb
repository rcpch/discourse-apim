# frozen_string_literal: true

module DiscourseApim
  class DashboardSerializer < ApplicationSerializer
    # The first of these has to come from before the figures do, so that nobody misses an update
    attributes :message_bus_last_id,
               :ready,
               :synced_at,
               :known_from,
               :error,
               :logs_problem,
               :widespread,
               :can_manage,
               :can_change_settings,
               :bulk_invitation,
               :totals,
               :days,
               :problems,
               :apis,
               :to_contact,
               :api_problems,
               :assistant_address

    has_many :keys, serializer: CustomerKeySerializer, embed: :objects
    has_many :plans, serializer: PlanUsageSerializer, embed: :objects
    has_one :report, serializer: RecipientSerializer, embed: :objects

    def message_bus_last_id
      MessageBus.last_id(Dashboard::CHANNEL)
    end

    def ready
      Sync.keys_synced_at.present?
    end

    def synced_at
      Sync.last_synced_at
    end

    def known_from
      Sync.known_from&.to_date
    end

    def error
      Sync.last_error
    end

    def logs_problem
      Sync.logs_problem if scope.is_admin?
    end

    def widespread
      AlertCheck.widespread
    end

    def can_manage
      scope.can_manage_apim?
    end

    def can_change_settings
      scope.is_admin?
    end

    # For your team to start from when they invite lots of customers, in the language the rest of
    # the email will be in. nil if this person can't do that.
    def bulk_invitation
      return if !scope.can_bulk_invite_apim_owners?
      { message: I18n.t("discourse_apim.bulk_invitation", locale: SiteSetting.default_locale) }
    end

    def to_contact
      FollowUps.new(scope).to_contact.size
    end

    def api_problems
      ApiHealth.problem_count
    end

    def assistant_address
      McpTools.address_for(scope.user, McpTools::ListCustomers)
    end
  end
end
