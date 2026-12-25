# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe DiscourseApim::Plan::Update do
  describe described_class::Contract, type: :model do
    subject(:contract) { described_class.new(arrangement: "", hidden: "true") }

    it { is_expected.to validate_presence_of(:plan_id) }

    it "is only invalid without a true or false if it was given a blank" do
      expect(described_class.new(plan_id: 1)).to be_valid
      expect(described_class.new(plan_id: 1, hidden: "")).not_to be_valid
      expect(described_class.new(plan_id: 1, requestable: "")).not_to be_valid
    end

    it "only has the choices it was given" do
      contract.valid?
      expect(contract.choices).to eq(arrangement: nil, hidden: true)
    end
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:acting_user, :admin)

    let(:azure) { FakeAzure.new }
    let(:plan) { DiscourseApim::Plan.find_by(azure_id: "paid") }
    let(:params) { { plan_id:, arrangement:, requestable: true } }
    let(:plan_id) { plan.id }
    let(:arrangement) { "paying" }
    let(:dependencies) { { guardian: acting_user.guardian } }

    before do
      set_up_apim
      sync
      plan.update!(guide_calls_per_month: 5000)
    end

    context "when the contract isn't valid" do
      let(:plan_id) { nil }

      it { is_expected.to fail_a_contract }
    end

    context "when they can't change the dashboard" do
      fab!(:acting_user, :user)

      it { is_expected.to fail_a_policy(:can_manage_plans) }
    end

    context "when the plan doesn't exist" do
      let(:plan_id) { 0 }

      it { is_expected.to fail_to_find_a_model(:plan) }
    end

    context "when the guide has more than a number in it" do
      let(:params) { { plan_id:, guide_calls_per_month: "10,000" } }

      it { is_expected.to fail_with_an_invalid_model(:plan) }
    end

    context "when a choice isn't valid" do
      let(:arrangement) { "barter" }

      it { is_expected.to fail_with_an_invalid_model(:plan) }

      it "changes and logs nothing" do
        expect { result }.not_to change { plan.reload.attributes }
        expect(UserHistory.where(custom_type: "apim_plan_changed")).to be_empty
      end
    end

    context "when everything's ok" do
      it { is_expected.to run_successfully }

      it "saves what they've chosen, and leaves the rest" do
        result

        expect(plan.reload).to have_attributes(
          arrangement: "paying",
          requestable: true,
          hidden: false,
          guide_calls_per_month: 5000,
        )
      end

      it "logs what it's like now" do
        result

        expect(UserHistory.where(custom_type: "apim_plan_changed").sole).to have_attributes(
          acting_user:,
          details: <<~TEXT.strip,
            plan: Paid
            guide_calls_per_month: 5000
            arrangement: paying
            hidden: false
            requestable: true
          TEXT
        )
      end
    end
  end
end
