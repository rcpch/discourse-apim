# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe DiscourseApim::Key::Reveal do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:key_id) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:jo) { Fabricate(:user, email: "jo@clinic.example") }
    fab!(:acting_user) { jo }

    let(:azure) { FakeAzure.new }
    let(:clinic_key) { key("free-clinic") }
    let(:params) { { key_id: } }
    let(:key_id) { clinic_key.id }
    let(:dependencies) { { guardian: acting_user.guardian } }

    before do
      set_up_apim
      azure.add_account("clinic", email: jo.email)
      sync
    end

    context "when the contract isn't valid" do
      let(:key_id) { nil }

      it { is_expected.to fail_a_contract }
    end

    context "when the key doesn't exist" do
      let(:key_id) { 0 }

      it { is_expected.to fail_to_find_a_model(:key) }
    end

    context "when it's somebody else's, even for an admin" do
      fab!(:acting_user, :admin)

      it { is_expected.to fail_a_policy(:can_see_key) }
    end

    context "when it's been turned off" do
      before { clinic_key.update!(state: "suspended") }

      it { is_expected.to fail_a_policy(:key_is_working) }
    end

    context "when Azure won't show it" do
      before { azure.stubs(:show_api_keys).raises(DiscourseApim::AzureApim::Error.new("Not now")) }

      it { is_expected.to fail_to_find_a_model(:secrets) }

      it "passes on Azure's error, and doesn't log that they've seen it" do
        expect(result["result.model.secrets"].exception).to be_a(DiscourseApim::AzureApim::Error)
        expect(UserHistory.where(custom_type: "apim_key_shown")).to be_empty
      end
    end

    context "when everything's ok" do
      it { is_expected.to run_successfully }

      it "gives them the key, and its spare" do
        expect(result.secrets).to eq(
          "primaryKey" => azure.secret("free-clinic"),
          "secondaryKey" => azure.secret("free-clinic", "secondary"),
        )
      end

      it "logs that they've seen it, without the key itself" do
        result

        expect(UserHistory.where(custom_type: "apim_key_shown").sole).to have_attributes(
          acting_user: jo,
          details: include("key: free-clinic").and(exclude(*result.secrets.values)),
        )
      end
    end
  end
end
