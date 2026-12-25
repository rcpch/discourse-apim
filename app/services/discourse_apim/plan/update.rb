# frozen_string_literal: true

module DiscourseApim
  # What your team has decided about a plan, which Azure doesn't record
  class Plan::Update
    include Service::Base

    CHOICES = %i[guide_calls_per_month arrangement hidden requestable]

    params do
      attribute :plan_id, :integer
      # Without a type, so that the model can refuse what isn't a number
      attribute :guide_calls_per_month
      attribute :arrangement, :string
      attribute :hidden, :boolean
      attribute :requestable, :boolean

      before_validation do
        self.arrangement = arrangement.presence
        self.guide_calls_per_month = guide_calls_per_month.to_s.strip.presence
      end

      validates :plan_id, presence: true
      validates :hidden, inclusion: [true, false], if: -> { provided?(:hidden) }
      validates :requestable, inclusion: [true, false], if: -> { provided?(:requestable) }

      def choices
        slice(*CHOICES.select { |name| provided?(name) })
      end
    end

    policy :can_manage_plans
    model :plan
    model :plan, :save_choices
    step :log

    private

    def can_manage_plans(guardian:)
      guardian.can_manage_apim?
    end

    def fetch_plan(params:)
      Plan.find_by(id: params.plan_id)
    end

    def save_choices(plan:, params:)
      plan.tap { plan.update(params.choices) }
    end

    def log(plan:, guardian:)
      StaffActionLogger.new(guardian.user).log_custom(
        "apim_plan_changed",
        plan: plan.name,
        **plan.slice(*CHOICES).symbolize_keys,
      )
    end
  end
end
