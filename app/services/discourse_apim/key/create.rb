# frozen_string_literal: true

module DiscourseApim
  # Gives somebody a key on a plan, or a group one that they'll all share
  class Key::Create
    include Service::Base

    params do
      attribute :plan_id, :string
      attribute :organisation, :string
      attribute :purpose, :string

      before_validation do
        self.organisation = organisation.to_s.strip.presence
        self.purpose = purpose.to_s.strip.presence
      end

      validates :plan_id, presence: true
      validates :organisation, length: { maximum: Key::MAX_ORGANISATION_LENGTH }
      validates :purpose, length: { maximum: Key::MAX_PURPOSE_LENGTH }

      def details
        slice(:organisation, :purpose).compact
      end
    end

    model :plan
    policy :can_have_key
    policy :says_what_its_for

    # Two at once could each make one
    lock(:owner) { model :key, :find_or_create_key }

    step :log
    step :tell_team

    private

    def fetch_plan(params:)
      Plan.offered.find_by(azure_id: params.plan_id)
    end

    # Plans that need approval are for admins to give to groups
    def can_have_key(owner:, plan:, guardian:)
      return guardian.is_admin? if owner.is_a?(Group)
      plan.self_service && owner == guardian.user
    end

    # Only for people getting their own. An admin who's giving a group one can add it later.
    def says_what_its_for(owner:, params:)
      return true if owner.is_a?(Group) || !SiteSetting.discourse_apim_ask_purpose
      params.organisation && params.purpose
    end

    def find_or_create_key(owner:, plan:, params:)
      Key::Action::FindOrCreate.call(owner:, plan:, details: params.details)
    end

    def log(key:, plan:, guardian:)
      AuditLog.record("key_created", key, by: guardian.user, plan: plan.name)
    end

    def tell_team(key:, guardian:)
      TeamNotice.tell("created_by", key, by: guardian.user)
    end
  end
end
