# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe DiscourseApim::Key::Create do
  describe described_class::Contract, type: :model do
    subject(:contract) { described_class.new(organisation: " Northshire Clinic\n", purpose: " ") }

    it { is_expected.to validate_presence_of(:plan_id) }
    it { is_expected.to validate_length_of(:organisation).is_at_most(200) }
    it { is_expected.to validate_length_of(:purpose).is_at_most(2000) }

    it "takes any spaces off the details, and leaves out blank ones" do
      contract.valid?
      expect(contract.details).to eq(organisation: "Northshire Clinic")
    end
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:jo) { Fabricate(:user, email: "jo@clinic.example") }
    fab!(:group) { Fabricate(:group, users: [jo]) }
    fab!(:acting_user) { jo }

    let(:azure) { FakeAzure.new }
    let(:params) { { plan_id:, organisation: "Northshire Clinic", purpose: } }
    let(:plan_id) { "free" }
    let(:purpose) { "Charts in our patient record" }
    let(:owner) { jo }
    let(:dependencies) { { guardian: acting_user.guardian, owner: } }

    before do
      set_up_apim
      sync
    end

    context "when the contract isn't valid" do
      let(:plan_id) { "" }

      it { is_expected.to fail_a_contract }
    end

    context "when the plan doesn't exist" do
      let(:plan_id) { "gone" }

      it { is_expected.to fail_to_find_a_model(:plan) }
    end

    context "when the plan isn't on offer" do
      before { DiscourseApim::Plan.find_by(azure_id: "free").update!(hidden: true) }

      it { is_expected.to fail_to_find_a_model(:plan) }
    end

    context "when the plan needs approval" do
      let(:plan_id) { "paid" }

      it { is_expected.to fail_a_policy(:can_have_key) }
    end

    context "when it's for another person" do
      fab!(:acting_user, :admin)

      it { is_expected.to fail_a_policy(:can_have_key) }
    end

    context "when it's for a group, and they aren't an admin" do
      let(:owner) { group }

      it { is_expected.to fail_a_policy(:can_have_key) }
    end

    context "when they haven't said what it's for" do
      let(:purpose) { " " }

      it { is_expected.to fail_a_policy(:says_what_its_for) }

      it "doesn't make anything in Azure" do
        expect { result }.not_to change { [azure.users.size, azure.subscriptions.size] }
      end
    end

    context "when they haven't said what it's for, and don't have to" do
      let(:purpose) { nil }

      before { SiteSetting.discourse_apim_ask_purpose = false }

      it { is_expected.to run_successfully }
    end

    context "when the one they already have has been turned off" do
      before do
        azure.add_account("clinic", email: jo.email)
        azure.change_subscription_state(sid: "free-clinic", state: "suspended")
      end

      it { is_expected.to fail_to_find_a_model(:key) }

      it "says why" do
        expect(result["result.model.key"].exception).to be_a(
          DiscourseApim::Key::Action::FindOrCreate::Suspended,
        )
      end
    end

    context "when Azure won't make one" do
      before do
        azure.stubs(:create_subscription_to_product).raises(
          DiscourseApim::AzureApim::Error.new("Not now"),
        )
      end

      it { is_expected.to fail_to_find_a_model(:key) }

      it "passes on Azure's error" do
        expect(result["result.model.key"].exception).to be_a(DiscourseApim::AzureApim::Error)
      end

      it "saves and logs nothing" do
        expect { result }.not_to change { [DiscourseApim::Key.count, UserHistory.count] }
      end
    end

    context "when everything's ok" do
      it { is_expected.to run_successfully }

      it "gives them a key, with what they've said about it" do
        result

        expect(DiscourseApim::Key.sole).to have_attributes(
          user: jo,
          group: nil,
          plan_azure_id: "free",
          state: "active",
          organisation: "Northshire Clinic",
          purpose: "Charts in our patient record",
        )
      end

      it "logs it" do
        result

        expect(UserHistory.where(custom_type: "apim_key_created").sole).to have_attributes(
          acting_user: jo,
          details: include("key: #{result.key.azure_id}").and(include("plan: Free")),
        )
      end

      it "tells the team" do
        colleague = Fabricate(:admin)
        SiteSetting.discourse_apim_team_group = Fabricate(:group, users: [colleague]).id
        result

        expect(colleague.notifications.sole.data_hash).to include(
          "kind" => "team.created_by",
          "username" => jo.username,
        )
      end
    end

    context "when an admin's giving a group one" do
      fab!(:acting_user, :admin)

      let(:owner) { group }
      let(:plan_id) { "paid" }
      let(:purpose) { nil }

      it { is_expected.to run_successfully }

      it "is for the whole group, on any plan" do
        result

        expect(DiscourseApim::Key.sole).to have_attributes(
          user: nil,
          group:,
          plan_azure_id: "paid",
          purpose: nil,
        )
      end
    end
  end
end
