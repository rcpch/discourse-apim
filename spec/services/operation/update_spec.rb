# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe DiscourseApim::Operation::Update do
  describe described_class::Contract, type: :model do
    subject(:contract) { described_class.new(example: '{"body": {"height": 104}, "other": 1}') }

    it { is_expected.to validate_presence_of(:api) }
    it { is_expected.to validate_presence_of(:endpoint) }
    it { is_expected.to allow_values(nil, "", "{}", '{"body": 1}').for(:example) }
    it { is_expected.not_to allow_values("{", "[]", "null", "104").for(:example) }

    it "is only invalid without a true or false if it was given a blank" do
      expect(described_class.new(api: "a", endpoint: "b")).to be_valid
      expect(described_class.new(api: "a", endpoint: "b", try_it: "")).not_to be_valid
    end

    it "only has the choices it was given, and the parts of an example that we use" do
      expect(contract.choices).to eq(custom_example: { "body" => { "height" => 104 } })
    end
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:acting_user, :admin)

    let(:azure) { FakeAzure.new }
    let(:operation) { DiscourseApim::Operation.sole }
    let(:params) { { api: "growth", endpoint:, **choices } }
    let(:endpoint) { "calculate" }
    let(:choices) { { try_it: true, example: '{"body": {"height": 104}}' } }
    let(:dependencies) { { guardian: acting_user.guardian } }

    before do
      set_up_apim
      azure.add_endpoint("growth", "post", "/calculate", id: "calculate")
      sync
    end

    context "when the contract isn't valid" do
      let(:choices) { { example: "{" } }

      it { is_expected.to fail_a_contract }
    end

    context "when they aren't an admin" do
      fab!(:acting_user, :moderator)

      it { is_expected.to fail_a_policy(:can_change_reference) }
    end

    context "when the endpoint doesn't exist" do
      let(:endpoint) { "gone" }

      it { is_expected.to fail_to_find_a_model(:operation) }
    end

    context "when everything's ok" do
      it { is_expected.to run_successfully }

      it "saves what they've chosen" do
        result

        expect(operation).to have_attributes(
          try_it: true,
          custom_example: {
            "body" => {
              "height" => 104,
            },
          },
        )
      end

      it "logs it" do
        result

        expect(UserHistory.where(custom_type: "apim_reference_changed").sole).to have_attributes(
          acting_user:,
          details: "api: Growth API\nendpoint: POST /calculate",
        )
      end
    end

    context "when the example is blank" do
      let(:choices) { { example: "" } }

      before { operation.update!(try_it: true, custom_example: { "body" => 1 }) }

      it { is_expected.to run_successfully }

      it "goes back to the one from the definition, and leaves the other choice" do
        result

        expect(operation.reload).to have_attributes(custom_example: nil, try_it: true)
      end
    end
  end
end
