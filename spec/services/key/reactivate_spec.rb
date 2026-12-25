# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe DiscourseApim::Key::Reactivate do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:key_id) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:acting_user, :admin)
    fab!(:jo) { Fabricate(:user, email: "jo@clinic.example") }

    let(:azure) { FakeAzure.new }
    let(:clinic_key) { key("free-clinic") }
    let(:params) { { key_id: } }
    let(:key_id) { clinic_key.id }
    let(:dependencies) { { guardian: acting_user.guardian } }
    let(:state) { "suspended" }

    before do
      set_up_apim
      azure.add_account("clinic", email: jo.email)
      azure.change_subscription_state(sid: "free-clinic", state:)
      sync
    end

    def state_in_azure
      azure.subscriptions["free-clinic"]["properties"]["state"]
    end

    context "when the contract isn't valid" do
      let(:key_id) { nil }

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

    context "when it's already working" do
      let(:state) { "active" }

      it { is_expected.to fail_a_policy(:key_is_suspended) }
    end

    context "when it's waiting for somebody to approve it in Azure" do
      let(:state) { "submitted" }

      it { is_expected.to fail_a_policy(:key_is_suspended) }
    end

    context "when Azure won't turn it back on" do
      before do
        azure.stubs(:change_subscription_state).raises(
          DiscourseApim::AzureApim::Error.new("Not now"),
        )
      end

      it { is_expected.to fail_with_exception(DiscourseApim::AzureApim::Error) }

      it "changes nothing" do
        expect { result }.not_to change { clinic_key.reload.attributes }
      end
    end

    context "when it was turned off in Azure" do
      it { is_expected.to run_successfully }

      it "turns it back on there" do
        expect { result }.to change { state_in_azure }.from("suspended").to("active")
      end

      it "turns it back on here too, without waiting for the next update" do
        freeze_time
        result

        expect(clinic_key.reload).to have_attributes(
          state: "active",
          state_changed_at: eq_time(Time.now),
        )
      end

      it "tells its owner" do
        expect { result }.to change { Jobs::DiscourseApim::MessageOwner.jobs.size }.by(1)
        expect(Jobs::DiscourseApim::MessageOwner.jobs.last["args"].first).to include(
          "about" => "reactivated",
          "key_id" => clinic_key.id,
        )
      end

      it "logs it" do
        result

        expect(UserHistory.where(custom_type: "apim_key_reactivated").sole).to have_attributes(
          acting_user:,
          details: include("free-clinic"),
        )
      end

      it "tells the rest of the team" do
        colleague = Fabricate(:admin)
        SiteSetting.discourse_apim_team_group =
          Fabricate(:group, users: [acting_user, colleague]).id
        result

        expect(acting_user.notifications).to be_empty
        expect(colleague.notifications.sole.data_hash).to include("kind" => "team.reactivated_by")
      end
    end

    context "when your team had said why it was turned off" do
      before { clinic_key.notices.suspended.create!(reason: "Unpaid", user: acting_user) }

      it "stops saying so" do
        expect { result }.to change { clinic_key.reload.notice }.to(nil)
      end

      it "still asks its owner to replace it, if you had" do
        request =
          clinic_key.notices.replacement_due.create!(
            reason: "It's an old one",
            due_on: 1.week.from_now,
            user: acting_user,
          )
        result

        expect(clinic_key.reload.notice).to eq(request)
      end
    end

    context "when it was turned off because nobody was using it" do
      let(:idle_check) { ask_if_needed(clinic_key, by: acting_user) }
      let(:notice) { clinic_key.notices.suspended.create!(reason: "Unused", user: acting_user) }

      before { idle_check.resolve("unanswered", notice:) }

      it "counts as still needing it, so nobody asks again too soon" do
        expect { result }.to change { idle_check.reload.outcome }.to("kept")
      end

      it "doesn't if it's been turned on, and off for another reason, since" do
        notice.update!(resolved_at: Time.now)

        expect { result }.not_to change { idle_check.reload.outcome }
      end
    end
  end
end
