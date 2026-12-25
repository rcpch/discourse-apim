# frozen_string_literal: true

class ReviewableApimPlanRequestSerializer < ReviewableSerializer
  attributes :agreed, :calls, :dashboard_path
  target_attributes :customer, :organisation, :purpose
  payload_attributes :plan, :current_plan, :reason

  has_one :plan_now, serializer: DiscourseApim::PlanSerializer, embed: :objects
  has_one :wanted_plan, serializer: DiscourseApim::PlanSerializer, embed: :objects

  def plan_now
    object.target&.plan
  end

  # nil if it's been deleted in Azure since
  def wanted_plan
    @wanted_plan ||= DiscourseApim::Plan.find_by(azure_id: object.plan_id)
  end

  # Whether everyone on the plan they want pays for it, if your team has said
  def agreed
    wanted_plan&.agreed
  end

  def calls
    days = DiscourseApim::Health::DAYS
    object.target.usages.daily.where(starts_at: (days - 1).days.ago.utc.beginning_of_day..).calls
  end

  def include_calls?
    object.target.present?
  end

  def dashboard_path
    "/apim?key=#{object.target_id}"
  end

  def include_dashboard_path?
    object.target.present?
  end
end
