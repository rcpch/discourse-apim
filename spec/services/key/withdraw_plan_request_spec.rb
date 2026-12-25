# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe DiscourseApim::Key::WithdrawPlanRequest do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:key_id) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:acting_user, :user)

    let(:azure) { FakeAzure.new }
    let(:clinic_key) { key("free-clinic") }
    let(:params) { { key_id: } }
    let(:key_id) { clinic_key.id }
    let(:dependencies) { { guardian: acting_user.guardian } }
    let(:plan_request) { ReviewableApimPlanRequest.sole }

    before do
      set_up_apim
      azure.add_account("clinic", email: "it@clinic.example")
      sync
      clinic_key.update!(user: acting_user)
      ask_for_plan(clinic_key, by: acting_user)
    end

    context "when the contract isn't valid" do
      let(:key_id) { nil }

      it { is_expected.to fail_a_contract }
    end

    context "when the key doesn't exist" do
      let(:key_id) { 0 }

      it { is_expected.to fail_to_find_a_model(:key) }
    end

    context "when the key isn't theirs" do
      before { clinic_key.update!(user: Fabricate(:user)) }

      it { is_expected.to fail_a_policy(:can_manage_key) }
    end

    context "when it's been answered" do
      before { plan_request.perform(Fabricate(:admin), :approve_apim_plan) }

      it { is_expected.to fail_to_find_a_model(:plan_request) }
    end

    context "when it's still waiting" do
      it { is_expected.to run_successfully }

      it "closes it, and says why" do
        result

        expect(plan_request.reload).to be_ignored
        expect(plan_request.reviewable_notes.sole).to have_attributes(
          user: acting_user,
          content: "They've withdrawn this request.",
        )
      end

      it "doesn't send them an answer" do
        expect { result }.not_to change { Jobs::SendSystemMessage.jobs.size }
      end
    end
  end
end
