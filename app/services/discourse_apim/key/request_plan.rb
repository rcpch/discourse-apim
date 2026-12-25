# frozen_string_literal: true

module DiscourseApim
  # Asks your team to move a key to a different plan. That waits in Discourse's review queue
  # until somebody approves it or turns it down.
  class Key::RequestPlan
    include Service::Base

    params do
      attribute :key_id, :integer
      attribute :plan_id, :string
      attribute :reason, :string

      before_validation { self.reason = reason.to_s.strip }

      validates :key_id, presence: true
      validates :plan_id, presence: true
      validates :reason, presence: true, length: { maximum: 1000 }
    end

    model :key
    policy :can_manage_key
    policy :key_is_working
    policy :nothing_waiting
    model :plan

    transaction do
      model :plan_request, :create_plan_request
      step :queue_plan_request
    end

    step :tell_team

    private

    def fetch_key(params:)
      Key.find_by(id: params.key_id)
    end

    def can_manage_key(guardian:, key:)
      guardian.can_manage_apim_owner?(key.owner)
    end

    def key_is_working(key:)
      key.active?
    end

    def nothing_waiting(key:)
      !key.plan_request
    end

    def fetch_plan(params:, key:)
      key.could_move_to(Plan.requestable).find { |plan| plan.azure_id == params.plan_id }
    end

    def create_plan_request(key:, plan:, params:, guardian:)
      details = {
        created_by: guardian.user,
        payload: {
          # Discourse uses this in notifications to whoever reviews it
          title:
            I18n.t(
              "discourse_apim.plan_request.title",
              locale: SiteSetting.default_locale,
              customer: key.customer,
            ),
          plan_id: plan.azure_id,
          plan: plan.name,
          current_plan: key.name,
          # In case somebody pastes a key in
          reason: KeyGuard.on? ? KeyGuard.clean(params.reason) : params.reason,
        },
        reviewable_by_moderator: ReviewableApimPlanRequest.for_moderators?,
      }
      plan_request =
        ReviewableApimPlanRequest.needs_review!(target: key, potential_spam: false, **details)
      # Otherwise it would say what they asked for last time
      plan_request.update!(created_at: Time.now, **details) if plan_request.reopened
      plan_request
    end

    # Sites can choose to only see things that lots of people have flagged, so this has to say
    # that it needs a review anyway
    def queue_plan_request(plan_request:, guardian:)
      needs_approval = ReviewableScore.types[:needs_approval]
      plan_request.add_score(guardian.user, needs_approval, force_review: true)
      # Discourse goes by this to remind moderators, even about ones that only admins can see
      plan_request.update!(latest_score: nil) if !plan_request.reviewable_by_moderator
    end

    def tell_team(key:, plan:, guardian:)
      TeamNotice.tell("plan_requested", key, by: guardian.user, plan: plan.name)
    end
  end
end
