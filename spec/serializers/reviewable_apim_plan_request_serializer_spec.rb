# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe ReviewableApimPlanRequestSerializer do
  subject(:json) do
    described_class.new(ReviewableApimPlanRequest.sole, scope: admin.guardian, root: false).as_json
  end

  let(:azure) { FakeAzure.new }
  let(:clinic_key) { key("free-clinic") }
  let(:paid_plan) { DiscourseApim::Plan.find_by(azure_id: "paid") }

  fab!(:admin)
  fab!(:ann) { Fabricate(:user, name: "Ann Lee") }

  before do
    set_up_apim
    azure.add_account("clinic", email: ann.email)
    sync
    clinic_key.update!(user: ann, organisation: "Hilltop Clinic", purpose: "Weather warnings")
    paid_plan.update!(arrangement: "paying", guide_calls_per_month: 2000)
    add_calls("free-clinic", [0, 29, 30], 10)
    ask_for_plan(clinic_key, by: ann)
  end

  it "has what your team needs to answer" do
    expect(json).to include(
      customer: "Ann Lee",
      organisation: "Hilltop Clinic",
      purpose: "Weather warnings",
      calls: 20,
      payload: {
        "reason" => "We're opening two more clinics",
        "plan" => "Paid",
        "current_plan" => "Free",
      },
      plan_now: include(name: "Free", quota_calls: 250),
      wanted_plan: include(name: "Paid", guide_calls_per_month: 2000),
      agreed: "paying",
      dashboard_path: "/apim?key=#{clinic_key.id}",
    )
  end

  it "still says what they asked for once the key and the plan have been deleted" do
    clinic_key.destroy!
    paid_plan.destroy!

    expect(json).to include(
      payload: include("plan" => "Paid", "current_plan" => "Free"),
      wanted_plan: nil,
      plan_now: nil,
    )
    expect(json.keys).not_to include(:customer, :organisation, :purpose, :calls, :dashboard_path)
  end
end
