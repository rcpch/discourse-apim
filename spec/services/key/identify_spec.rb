# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe DiscourseApim::Key::Identify do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:api_key) }
    it { is_expected.to validate_length_of(:api_key).is_at_most(1000) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:analyst, :user)
    fab!(:team) { Fabricate(:group, users: [analyst]) }

    let(:azure) { FakeAzure.new }
    let(:clinic_key) { key("free-clinic") }
    let(:params) { { api_key: } }
    let(:api_key) { azure.secret("free-clinic") }
    let(:dependencies) { { guardian: analyst.guardian } }

    before do
      SiteSetting.discourse_apim_dashboard_groups = team.id.to_s
      set_up_apim
      azure.add_account("clinic", email: "it@clinic.example")
      sync
      DiscourseApim::Fingerprints.new.update
    end

    context "when the contract isn't valid" do
      let(:api_key) { " " }

      it { is_expected.to fail_a_contract }
    end

    context "when they can't see the dashboard" do
      fab!(:outsider, :user)

      let(:dependencies) { { guardian: outsider.guardian } }

      it { is_expected.to fail_a_policy(:can_see_dashboard) }
    end

    context "when it's a customer's key" do
      it { is_expected.to run_successfully }

      it "says whose it is, and that it works" do
        expect(result).to have_attributes(key: clinic_key, status: "works")
      end

      it "doesn't read everyone else's again" do
        expect_not_enqueued_with(job: Jobs::DiscourseApim::CheckKeys) { result }
      end
    end

    context "when it's the customer's spare key" do
      let(:api_key) { azure.secret("free-clinic", "secondary") }

      it "says the same" do
        expect(result).to have_attributes(key: clinic_key, status: "works")
      end
    end

    context "when it's in the middle of something, such as a command" do
      let(:api_key) { "curl -H 'Subscription-Key: #{azure.secret("free-clinic")}' api.example" }

      it "still finds it" do
        expect(result).to have_attributes(key: clinic_key, status: "works")
      end
    end

    context "when the key has been turned off" do
      before { clinic_key.update!(state: "suspended") }

      it "says so" do
        expect(result).to have_attributes(key: clinic_key, status: "turned_off")
      end
    end

    context "when it's been replaced in Azure since we last looked" do
      let!(:api_key) { azure.secret("free-clinic") }

      before { azure.replace_key(sid: "free-clinic", slot: "primary") }

      it "says that it doesn't work any more, and remembers the new one" do
        expect(result).to have_attributes(key: clinic_key, status: "replaced")
        expect(DiscourseApim::KeyGuard.find(azure.secret("free-clinic"))).to be_present
      end
    end

    context "when it's been deleted in Azure since the last update" do
      before { azure.subscriptions.delete("free-clinic") }

      it "says that it doesn't work any more" do
        expect(result).to have_attributes(key: clinic_key, status: "replaced")
      end
    end

    context "when it's the one that Azure makes for every service" do
      let!(:api_key) { azure.secret("master", "secondary") }

      it "says so, as it works for every API" do
        expect(result.status).to eq("built_in")
      end

      it "isn't anyone's once it's been replaced" do
        azure.replace_key(sid: "master", slot: "secondary")
        expect(result.status).to eq("unknown")
      end
    end

    context "when we don't recognise it" do
      let(:api_key) { "b" * 32 }

      it "reads every key again before saying that it isn't anyone's" do
        expect_enqueued_with(job: Jobs::DiscourseApim::CheckKeys) do
          expect(result).to have_attributes(key: nil, status: "checking")
        end
      end

      it "says that it isn't anyone's if they've just been read" do
        DiscourseApim::Fingerprints.new.update_all

        expect_not_enqueued_with(job: Jobs::DiscourseApim::CheckKeys) do
          expect(result).to have_attributes(key: nil, status: "unknown")
        end
      end
    end

    context "when Azure isn't working" do
      before do
        azure.stubs(:show_api_keys).raises(DiscourseApim::AzureApim::Error.new("Azure is down"))
      end

      it "doesn't guess" do
        expect { result }.to raise_error(DiscourseApim::AzureApim::Error)
      end
    end
  end
end
