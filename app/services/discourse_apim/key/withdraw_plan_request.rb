# frozen_string_literal: true

module DiscourseApim
  # For someone who's asked for a different plan and changed their mind
  class Key::WithdrawPlanRequest
    include Service::Base

    params do
      attribute :key_id, :integer
      validates :key_id, presence: true
    end

    model :key
    policy :can_manage_key
    model :plan_request
    step :withdraw

    private

    def fetch_key(params:)
      Key.find_by(id: params.key_id)
    end

    def can_manage_key(guardian:, key:)
      guardian.can_manage_apim_owner?(key.owner)
    end

    def fetch_plan_request(key:)
      key.plan_request
    end

    def withdraw(plan_request:, guardian:)
      plan_request.perform(guardian.user, :withdraw, { by_customer: true })
    end
  end
end
