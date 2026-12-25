# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe DiscourseApim::Key::TryEndpoint do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:key_id) }
    it { is_expected.to validate_presence_of(:api) }
    it { is_expected.to validate_presence_of(:endpoint) }
    it { is_expected.to allow_values(nil, {}, { "year" => 2019 }).for(:parameters) }
    it { is_expected.not_to allow_values("year", ["year"]).for(:parameters) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:jo) { Fabricate(:user, email: "jo@clinic.example") }
    fab!(:acting_user) { jo }

    let(:azure) { FakeAzure.new }
    let(:clinic_key) { key("free-clinic") }
    let(:params) { { key_id:, api:, endpoint:, parameters:, body: '{"height": 104}' } }
    let(:key_id) { clinic_key.id }
    let(:api) { "growth" }
    let(:endpoint) { "scores" }
    let(:parameters) { { "year" => 2019 } }
    let(:dependencies) { { guardian: acting_user.guardian } }
    let(:operation) { DiscourseApim::Operation.find_by(api_azure_id: "growth", azure_id: "scores") }
    let!(:request) do
      stub_request(:post, "https://example.azure-api.net/growth/v1/scores?year=2019").with(
        body: '{"height": 104}',
        headers: {
          "Subscription-Key" => azure.secret("free-clinic"),
        },
      ).to_return(status: 200, body: "It worked")
    end

    before do
      set_up_apim
      azure.add_api("other", path: "other")
      azure.add_account("clinic", email: jo.email)
      azure.add_endpoint(
        "growth",
        "post",
        "/scores",
        id: "scores",
        parameters: [{ name: "year", in: "query", required: true }],
        requestBody: {
          content: {
            "application/json" => {
            },
          },
        },
      )
      azure.add_endpoint("other", "get", "/", id: "root")
      sync
      operation.update!(try_it: true)
    end

    context "when the contract isn't valid" do
      let(:parameters) { "year" }

      it { is_expected.to fail_a_contract }
    end

    context "when the key doesn't exist" do
      let(:key_id) { 0 }

      it { is_expected.to fail_to_find_a_model(:key) }
    end

    context "when it's somebody else's key" do
      fab!(:acting_user, :admin)

      it { is_expected.to fail_a_policy(:can_use_key) }
    end

    context "when the key's been turned off" do
      before { clinic_key.update!(state: "suspended") }

      it { is_expected.to fail_a_policy(:key_is_working) }
    end

    context "when the key isn't for that API" do
      let(:api) { "other" }
      let(:endpoint) { "root" }

      it { is_expected.to fail_to_find_a_model(:operation) }
    end

    context "when the endpoint doesn't exist" do
      let(:endpoint) { "gone" }

      it { is_expected.to fail_to_find_a_model(:operation) }
    end

    context "when an admin hasn't allowed it for that endpoint" do
      before { operation.update!(try_it: false) }

      it { is_expected.to fail_a_policy(:can_try_operation) }

      it "doesn't make the call" do
        result
        expect(request).not_to have_been_requested
      end
    end

    context "when it hasn't been allowed, but they're an admin" do
      before do
        operation.update!(try_it: false)
        jo.update!(admin: true)
      end

      it { is_expected.to run_successfully }
    end

    context "without a value that it needs" do
      let(:parameters) { nil }

      it { is_expected.to fail_to_find_a_model(:response) }

      it "says why" do
        expect(result["result.model.response"].exception).to be_a(DiscourseApim::TryIt::Invalid)
      end
    end

    context "when Azure won't show the key" do
      before { azure.stubs(:show_api_keys).raises(DiscourseApim::AzureApim::Error.new("Not now")) }

      it { is_expected.to fail_to_find_a_model(:response) }

      it "passes on Azure's error" do
        expect(result["result.model.response"].exception).to be_a(DiscourseApim::AzureApim::Error)
      end
    end

    context "when everything's ok" do
      it { is_expected.to run_successfully }

      it "makes the call with their key and what they've entered, and gives back the answer" do
        expect(result.response).to include(status: 200, body: "It worked")
        expect(request).to have_been_requested.once
      end
    end
  end
end
