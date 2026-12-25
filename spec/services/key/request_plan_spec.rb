# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe DiscourseApim::Key::RequestPlan do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:key_id) }
    it { is_expected.to validate_presence_of(:plan_id) }
    it { is_expected.to validate_presence_of(:reason) }
    it { is_expected.to validate_length_of(:reason).is_at_most(1000) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:admin)
    fab!(:acting_user, :user)
    fab!(:clinic) { Fabricate(:group, full_name: "Hilltop Clinic") }

    let(:azure) { FakeAzure.new }
    let(:clinic_key) { key("free-clinic") }
    let(:paid_plan) { DiscourseApim::Plan.find_by(azure_id: "paid") }
    let(:params) { { key_id:, plan_id: "paid", reason: } }
    let(:key_id) { clinic_key.id }
    let(:reason) { " We're opening two more clinics " }
    let(:dependencies) { { guardian: acting_user.guardian } }
    let(:plan_request) { ReviewableApimPlanRequest.sole }

    before do
      set_up_apim
      azure.add_account("clinic", email: "it@clinic.example")
      sync
      clinic.add_owner(acting_user)
      clinic_key.update!(group: clinic)
      paid_plan.update!(requestable: true)
    end

    context "when the contract isn't valid" do
      let(:reason) { " " }

      it { is_expected.to fail_a_contract }
    end

    context "when the key doesn't exist" do
      let(:key_id) { 0 }

      it { is_expected.to fail_to_find_a_model(:key) }
    end

    context "when they're in the group that has the key, but aren't one of its owners" do
      fab!(:colleague, :user)

      let(:dependencies) { { guardian: colleague.guardian } }

      before { clinic.add(colleague) }

      it { is_expected.to fail_a_policy(:can_manage_key) }
    end

    context "when the key has been turned off" do
      before { clinic_key.update!(state: "suspended") }

      it { is_expected.to fail_a_policy(:key_is_working) }
    end

    context "when someone has already asked" do
      before { ask_for_plan(clinic_key, by: admin) }

      it { is_expected.to fail_a_policy(:nothing_waiting) }
    end

    context "when customers can't ask for the plan" do
      before { paid_plan.update!(requestable: false) }

      it { is_expected.to fail_to_find_a_model(:plan) }
    end

    context "when the plan isn't offered to anyone new" do
      before { paid_plan.update!(hidden: true) }

      it { is_expected.to fail_to_find_a_model(:plan) }
    end

    context "when the plan doesn't have every API that the key can use" do
      before { paid_plan.update!(api_ids: []) }

      it { is_expected.to fail_to_find_a_model(:plan) }
    end

    context "when the key is already on the plan" do
      before { clinic_key.update!(plan: paid_plan) }

      it { is_expected.to fail_to_find_a_model(:plan) }
    end

    context "when customers can ask for the plan" do
      let(:reminder) { Jobs::PendingReviewablesReminder.new }

      it { is_expected.to run_successfully }

      it "waits for an answer, with what they've said" do
        result

        expect(clinic_key.reload.plan_request).to eq(plan_request)
        expect(plan_request).to have_attributes(
          created_by: acting_user,
          target: clinic_key,
          plan_id: "paid",
          plan: "Paid",
          current_plan: "Free",
          reason: "We're opening two more clinics",
          reviewable_by_moderator: false,
        )
      end

      it "says who it's from, for Discourse's notifications" do
        result

        expect(plan_request.payload["title"]).to eq("Hilltop Clinic asked for a different API plan")
      end

      it "is in the review queue, even if that only shows what matters most" do
        SiteSetting.reviewable_default_visibility = "high"
        Reviewable.set_priorities(high: 100)
        result

        expect(Reviewable.list_for(admin)).to contain_exactly(plan_request)
      end

      it "doesn't have Discourse remind moderators, as they can't see it" do
        result
        freeze_time 3.days.from_now
        reminder.execute(nil)

        expect(reminder.sent_reminder).to eq(false)
      end

      it "tells the team" do
        team = Fabricate(:group, users: [admin])
        SiteSetting.discourse_apim_team_group = team.id
        result

        expect(admin.notifications.sole.data_hash).to include(
          "kind" => "team.plan_requested",
          "customer" => "Hilltop Clinic",
          "username" => acting_user.username,
          "key_name" => "Free",
          "plan" => "Paid",
        )
      end
    end

    context "when moderators can see and change the dashboard" do
      let(:reminder) { Jobs::PendingReviewablesReminder.new }

      before do
        moderators = Group::AUTO_GROUPS[:moderators].to_s
        SiteSetting.discourse_apim_dashboard_groups = moderators
        SiteSetting.discourse_apim_manager_groups = moderators
      end

      it "lets them answer" do
        result

        expect(plan_request).to have_attributes(reviewable_by_moderator: true)
      end

      it "has Discourse remind them if nobody does" do
        result
        freeze_time 3.days.from_now
        reminder.execute(nil)

        expect(reminder.sent_reminder).to eq(true)
      end
    end

    context "when they've pasted a key in with their reason" do
      let(:reason) { "Our key is #{azure.secret("free-clinic")}" }

      before { DiscourseApim::Fingerprints.new.update }

      it "leaves the key out" do
        result

        expect(plan_request.reason).to eq("Our key is [API key removed]")
      end
    end

    context "when they've been turned down before" do
      let(:last_request) { ask_for_plan(clinic_key, by: admin, reason: "They rang us") }

      before do
        last_request.perform(admin, :decline_apim_plan, reason: "Not until April")
        freeze_time 2.days.from_now
      end

      it "asks again, keeping the reason why" do
        result

        expect(plan_request).to eq(last_request)
        expect(plan_request).to have_attributes(
          created_by: acting_user,
          created_at: eq_time(Time.now),
          reason: "We're opening two more clinics",
        )
        expect(plan_request).to be_pending
        expect(plan_request.reviewable_notes.sole.content).to eq("Not until April")
      end
    end
  end
end
