# frozen_string_literal: true

module DiscourseApim
  # Moves a key to a different plan in Azure. The key itself stays the same, so nothing that uses
  # it has to change.
  class Key::MoveToPlan
    include Service::Base

    params do
      attribute :key_id, :integer
      attribute :plan_id, :string

      validates :key_id, presence: true
      validates :plan_id, presence: true
    end

    policy :can_manage_keys
    model :key
    policy :key_is_working
    model :plan

    # Somebody might have already moved it, in Azure
    only_if(:on_another_plan) do
      policy :can_still_call_everything
      model :old_name

      try(AzureApim::Error) { step :move_in_azure }

      step :move_here
      step :log
      step :tell_team
    end

    private

    def can_manage_keys(guardian:)
      guardian.can_manage_apim?
    end

    def fetch_key(params:)
      Key.find_by(id: params.key_id)
    end

    def key_is_working(key:)
      key.active?
    end

    def fetch_plan(params:)
      Plan.find_by(azure_id: params.plan_id)
    end

    def on_another_plan(key:, plan:)
      key.plan_azure_id != plan.azure_id
    end

    # The plan could have changed since they asked for it
    def can_still_call_everything(key:, plan:)
      key.could_move_to([plan]).any?
    end

    def fetch_old_name(key:)
      key.name
    end

    def move_in_azure(key:, plan:)
      AzureApim.instance.move_subscription(sid: key.azure_id, product: plan.azure_id)
    end

    # Its own guide was for the plan it was on. So was what's been agreed about paying, if your
    # team has said what people on the new plan agree to and the key isn't your own.
    def move_here(key:, plan:)
      key.update!(
        plan:,
        api: nil,
        plan_changed_at: Time.now,
        guide_calls_per_month: nil,
        arrangement: (key.arrangement if !plan.agreed || key.arrangement == "ours"),
      )
    end

    def log(key:, old_name:, guardian:)
      AuditLog.record("key_moved", key, by: guardian.user, from: old_name, to: key.name)
    end

    def tell_team(key:, old_name:, guardian:)
      TeamNotice.tell("moved_by", key, by: guardian.user, from: old_name)
    end
  end
end
