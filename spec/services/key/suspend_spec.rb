# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe DiscourseApim::Key::Suspend do
  describe described_class::Contract, type: :model do
    subject(:contract) { described_class.new(reason: "  Unpaid \n") }

    it { is_expected.to validate_presence_of(:key_id) }
    it { is_expected.to validate_presence_of(:reason) }
    it { is_expected.to validate_length_of(:reason).is_at_most(1000) }

    it "takes any spaces off the reason" do
      contract.valid?
      expect(contract.reason).to eq("Unpaid")
    end
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:acting_user, :admin)
    fab!(:jo) { Fabricate(:user, email: "jo@clinic.example") }

    let(:azure) { FakeAzure.new }
    let(:clinic_key) { key("free-clinic") }
    let(:params) { { key_id:, reason: } }
    let(:key_id) { clinic_key.id }
    let(:reason) { "Your contract has ended." }
    let(:dependencies) { { guardian: acting_user.guardian } }
    let(:notice) { DiscourseApim::OwnerNotice.sole }

    before do
      set_up_apim
      azure.add_account("clinic", email: jo.email)
      sync
    end

    def state_in_azure
      azure.subscriptions["free-clinic"]["properties"]["state"]
    end

    context "when the contract isn't valid" do
      let(:reason) { " " }

      it { is_expected.to fail_a_contract }
    end

    context "when they can't change the dashboard" do
      fab!(:acting_user, :user)

      it { is_expected.to fail_a_policy(:can_manage_keys) }
    end

    context "when the key doesn't exist" do
      let(:key_id) { 0 }

      it { is_expected.to fail_to_find_a_model(:key) }
    end

    context "when it's already been turned off" do
      before { clinic_key.update!(state: "suspended") }

      it { is_expected.to fail_a_policy(:key_is_working) }
    end

    context "when Azure won't turn it off" do
      before do
        azure.stubs(:change_subscription_state).raises(
          DiscourseApim::AzureApim::Error.new("Not now"),
        )
      end

      it { is_expected.to fail_with_exception(DiscourseApim::AzureApim::Error) }

      it "changes nothing, and tells nobody" do
        expect { result }.not_to change { clinic_key.reload.attributes }
        expect(DiscourseApim::OwnerNotice.count).to eq(0)
        expect(Jobs::DiscourseApim::MessageOwner.jobs).to be_empty
      end
    end

    context "when everything's ok" do
      it { is_expected.to run_successfully }

      it "turns it off in Azure" do
        expect { result }.to change { state_in_azure }.from("active").to("suspended")
      end

      it "turns it off here too, without waiting for the next update" do
        freeze_time
        result

        expect(clinic_key.reload).to have_attributes(
          state: "suspended",
          state_changed_at: eq_time(Time.now),
        )
      end

      it "keeps the reason, for its owner to see" do
        result

        expect(notice).to have_attributes(
          key: clinic_key,
          user: acting_user,
          kind: "suspended",
          reason: "Your contract has ended.",
          resolved_at: nil,
        )
      end

      it "tells its owner" do
        expect { result }.to change { Jobs::DiscourseApim::MessageOwner.jobs.size }.by(1)
        expect(Jobs::DiscourseApim::MessageOwner.jobs.last["args"].first).to include(
          "about" => "suspended",
          "key_id" => clinic_key.id,
          "notice_id" => notice.id,
        )
      end

      it "logs it" do
        result

        expect(UserHistory.where(custom_type: "apim_key_suspended").sole).to have_attributes(
          acting_user:,
          details: include("free-clinic").and(include("reason: Your contract has ended.")),
        )
      end

      it "tells the rest of the team" do
        colleague = Fabricate(:admin)
        SiteSetting.discourse_apim_team_group =
          Fabricate(:group, users: [acting_user, colleague]).id
        result

        expect(acting_user.notifications).to be_empty
        expect(colleague.notifications.sole.data_hash).to include(
          "kind" => "team.suspended_by",
          "username" => acting_user.username,
        )
      end
    end

    context "when there's an API key in the reason" do
      let(:reason) { "We found #{azure.secret("free-clinic")} on a public website." }

      before { DiscourseApim::Fingerprints.new.update }

      it "leaves that out of everything" do
        result

        expect(notice.reason).to eq("We found [API key removed] on a public website.")
        expect(UserHistory.last.details).to include(notice.reason)
      end
    end
  end
end
