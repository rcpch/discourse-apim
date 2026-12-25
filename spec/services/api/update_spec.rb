# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe DiscourseApim::Api::Update do
  describe described_class::Contract, type: :model do
    subject(:contract) { described_class.new(first_endpoint: "") }

    it { is_expected.to validate_presence_of(:api) }

    it "only has the choices it was given" do
      contract.valid?
      expect(contract.choices).to eq(first_operation_azure_id: nil)
    end
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:acting_user, :admin)

    let(:azure) { FakeAzure.new }
    let(:growth_api) { DiscourseApim::Api.find_by(azure_id: "growth") }
    let(:params) { { api:, **choices } }
    let(:api) { "growth" }
    let(:choices) { { listed: false, first_endpoint: "calculate" } }
    let(:dependencies) { { guardian: acting_user.guardian } }

    before do
      set_up_apim
      sync
    end

    context "when the contract isn't valid" do
      let(:api) { "" }

      it { is_expected.to fail_a_contract }
    end

    context "when they aren't an admin" do
      fab!(:acting_user, :moderator)

      it { is_expected.to fail_a_policy(:can_change_reference) }
    end

    context "when the API doesn't exist" do
      let(:api) { "gone" }

      it { is_expected.to fail_to_find_a_model(:api) }
    end

    context "when everything's ok" do
      it { is_expected.to run_successfully }

      it "saves what they've chosen" do
        result

        expect(growth_api).to have_attributes(listed: false, first_operation_azure_id: "calculate")
      end

      it "logs it" do
        result

        expect(UserHistory.where(custom_type: "apim_reference_changed").sole).to have_attributes(
          acting_user:,
          details: "api: Growth API",
        )
      end
    end

    context "when a choice is blank" do
      let(:choices) { { listed: "" } }

      before { growth_api.update!(listed: false, first_operation_azure_id: "calculate") }

      it { is_expected.to run_successfully }

      it "goes back to following the plans on offer, and leaves the other choice" do
        result

        expect(growth_api.reload).to have_attributes(
          listed: nil,
          first_operation_azure_id: "calculate",
        )
      end
    end
  end
end
