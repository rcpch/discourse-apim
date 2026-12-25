# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe DiscourseApim::Key::MoveToPlan do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:key_id) }
    it { is_expected.to validate_presence_of(:plan_id) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:acting_user, :admin)

    let(:azure) { FakeAzure.new }
    let(:clinic_key) { key("free-clinic") }
    let(:paid_plan) { DiscourseApim::Plan.find_by(azure_id: "paid") }
    let(:params) { { key_id:, plan_id: } }
    let(:key_id) { clinic_key.id }
    let(:plan_id) { "paid" }
    let(:dependencies) { { guardian: acting_user.guardian } }

    before do
      set_up_apim
      azure.add_account("clinic", email: "it@clinic.example")
      sync
    end

    def plan_in_azure(sid = "free-clinic")
      azure.subscriptions[sid]["properties"]["scope"]
    end

    context "when the contract isn't valid" do
      let(:plan_id) { nil }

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

    context "when the key has been turned off" do
      before { clinic_key.update!(state: "suspended") }

      it { is_expected.to fail_a_policy(:key_is_working) }
    end

    context "when the plan doesn't exist" do
      let(:plan_id) { "gone" }

      it { is_expected.to fail_to_find_a_model(:plan) }
    end

    context "when the plan doesn't have every API that the key can use" do
      before { paid_plan.update!(api_ids: []) }

      it { is_expected.to fail_a_policy(:can_still_call_everything) }
    end

    context "when Azure won't move it" do
      before do
        azure.stubs(:move_subscription).raises(DiscourseApim::AzureApim::Error.new("Not now"))
      end

      it { is_expected.to fail_with_exception(DiscourseApim::AzureApim::Error) }

      it "leaves it as it is" do
        expect { result }.not_to change { clinic_key.reload.attributes }
      end
    end

    context "when it's already on the plan" do
      before { clinic_key.update!(plan: paid_plan, guide_calls_per_month: 500) }

      it "leaves it as it is" do
        azure.expects(:move_subscription).never

        expect { result }.not_to change { clinic_key.reload.attributes }
        expect(result).to run_successfully
      end
    end

    context "when it's on another plan" do
      it { is_expected.to run_successfully }

      it "moves it in Azure" do
        expect { result }.to change { plan_in_azure }.from("/products/free").to("/products/paid")
      end

      it "moves it here too, without waiting for the next update" do
        freeze_time
        result

        expect(clinic_key.reload).to have_attributes(
          plan: paid_plan,
          plan_changed_at: eq_time(Time.now),
        )
      end

      it "logs it" do
        result

        expect(UserHistory.where(custom_type: "apim_key_moved").sole).to have_attributes(
          acting_user:,
          details: include("free-clinic").and(include("from: Free")).and(include("to: Paid")),
        )
      end

      it "tells the rest of the team" do
        colleague = Fabricate(:admin)
        SiteSetting.discourse_apim_team_group =
          Fabricate(:group, users: [acting_user, colleague]).id
        result

        expect(acting_user.notifications).to be_empty
        expect(colleague.notifications.sole.data_hash).to include(
          "kind" => "team.moved_by",
          "username" => acting_user.username,
          "from" => "Free",
          "key_name" => "Paid",
        )
      end
    end

    context "when it was for one API, instead of on a plan" do
      let(:clinic_key) { key("growth-clinic") }

      before do
        azure.create_subscription_to_product(
          sid: "growth-clinic",
          user: "clinic",
          product: "free",
          email: "it@clinic.example",
          scope: "/apis/growth",
        )
        sync
      end

      it "only has the plan afterwards" do
        expect { result }.to change { plan_in_azure("growth-clinic") }.to("/products/paid")
        expect(clinic_key.reload).to have_attributes(plan: paid_plan, api: nil)
      end
    end

    context "when it had its own guide" do
      before { clinic_key.update!(guide_calls_per_month: 500) }

      it "loses that, as it was about the old plan" do
        expect { result }.to change { clinic_key.reload.guide_calls_per_month }.to(nil)
      end
    end

    context "when something had been agreed for this key" do
      before { clinic_key.update!(arrangement: "free") }

      it "goes by what's agreed for the new plan" do
        paid_plan.update!(arrangement: "paying")

        expect { result }.to change { clinic_key.reload.agreed }.from("free").to("paying")
      end

      it "keeps it if nobody's said what's agreed for the new plan" do
        expect { result }.not_to change { clinic_key.reload.agreed }
      end
    end

    context "when it's one of your own" do
      before { clinic_key.update!(arrangement: "ours") }

      it "still is" do
        paid_plan.update!(arrangement: "paying")

        expect { result }.not_to change { clinic_key.reload.agreed }
      end
    end
  end
end
