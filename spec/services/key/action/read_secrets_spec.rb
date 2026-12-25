# frozen_string_literal: true

require_relative "../../../support/fake_azure"

RSpec.describe DiscourseApim::Key::Action::ReadSecrets do
  describe ".call" do
    subject(:secrets) { described_class.call(key: clinic_key) }

    let(:azure) { FakeAzure.new }
    let(:clinic_key) { key("free-clinic") }
    let(:both) { [azure.secret("free-clinic"), azure.secret("free-clinic", "secondary")] }

    before do
      set_up_apim
      azure.add_account("clinic", email: "it@clinic.example")
      sync
    end

    it "gives back both of the key's values" do
      expect(secrets.values_at("primaryKey", "secondaryKey")).to eq(both)
    end

    it "keeps what's needed to recognise them again" do
      freeze_time
      secrets

      expect(clinic_key.reload).to have_attributes(
        fingerprints: both.map { |secret| DiscourseApim::Fingerprints.of(secret) },
        fingerprinted_at: eq_time(Time.now),
      )
    end

    it "never keeps the values themselves" do
      secrets

      expect(clinic_key.reload.attributes.to_json).to exclude(*both)
    end

    context "when Azure won't show them" do
      before { azure.stubs(:show_api_keys).raises(DiscourseApim::AzureApim::Error.new("Not now")) }

      it "passes on Azure's error, and changes nothing" do
        expect { secrets }.to raise_error(DiscourseApim::AzureApim::Error, "Not now")
        expect(clinic_key.reload).to have_attributes(fingerprints: [], fingerprinted_at: nil)
      end
    end
  end
end
