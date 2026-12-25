# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe DiscourseApim::Key::Retire do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:key_id) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, options:, **dependencies) }

    fab!(:admin)
    fab!(:colleague, :admin)
    fab!(:team) { Fabricate(:group, users: [admin, colleague]) }
    fab!(:acting_user) { Fabricate(:user, email: "jo@clinic.example") }

    let(:azure) { FakeAzure.new }
    let(:clinic_key) { key("free-clinic") }
    let(:params) { { key_id:, token: } }
    let(:options) { {} }
    let(:key_id) { clinic_key.id }
    let(:token) { nil }
    let(:dependencies) { { guardian: acting_user.guardian } }
    let(:email) { nil }
    let(:idle_check) { ask_if_needed(clinic_key, by: admin, email:, due_on: Date.new(2027, 1, 22)) }
    let(:notice) { DiscourseApim::OwnerNotice.sole }

    before do
      freeze_time Time.utc(2026, 12, 25, 14, 30)
      set_up_apim
      SiteSetting.discourse_apim_team_group = team.id
      azure.add_account("clinic", email: acting_user.email)
      azure.add_account("school", email: "it@school.example")
      azure.record("free-school", 1.hour.ago, success: 5)
      sync
      idle_check
    end

    def state_in_azure
      azure.subscriptions["free-clinic"]["properties"]["state"]
    end

    context "when the contract isn't valid" do
      let(:key_id) { nil }

      it { is_expected.to fail_a_contract }
    end

    context "when nobody's asked about it" do
      let(:idle_check) { nil }

      it { is_expected.to fail_to_find_a_model(:idle_check) }
    end

    context "when it isn't theirs" do
      fab!(:stranger, :user)

      let(:dependencies) { { guardian: stranger.guardian } }

      it { is_expected.to fail_a_policy(:can_answer) }
    end

    context "when somebody's already said that it's needed" do
      before { idle_check.resolve("kept") }

      it { is_expected.to fail_a_policy(:still_waiting) }
    end

    context "when somebody's used it since" do
      before { clinic_key.update!(last_called_at: 1.hour.ago) }

      it { is_expected.to fail_a_policy(:still_waiting) }
    end

    context "when Azure won't turn it off" do
      before do
        azure.stubs(:change_subscription_state).raises(
          DiscourseApim::AzureApim::Error.new("Not now"),
        )
      end

      it { is_expected.to fail_with_exception(DiscourseApim::AzureApim::Error) }

      it "changes nothing, and tells nobody" do
        expect { result }.not_to change {
          [clinic_key.reload.attributes, idle_check.reload.attributes]
        }
        expect(DiscourseApim::OwnerNotice.count).to eq(0)
        expect(Jobs::DiscourseApim::MessageOwner.jobs).to be_empty
        expect(colleague.notifications).to be_empty
      end
    end

    context "when its owner says they don't need it" do
      it { is_expected.to run_successfully }

      it "turns it off in Azure" do
        expect { result }.to change { state_in_azure }.from("active").to("suspended")
      end

      it "turns it off here too, and says why" do
        result

        expect(clinic_key.reload).to have_attributes(
          state: "suspended",
          state_changed_at: eq_time(Time.now),
          notice:,
        )
        expect(notice).to have_attributes(
          user: acting_user,
          reason: "Nobody's been using it, and we were told that it isn't needed any more.",
        )
        expect(idle_check.reload).to have_attributes(
          outcome: "declined",
          resolved_at: eq_time(Time.now),
          notice:,
        )
      end

      it "tells them how to turn it back on, as somebody else in a group might need it" do
        result

        expect(Jobs::DiscourseApim::MessageOwner.jobs.sole["args"].first).to include(
          "about" => "retired",
          "key_id" => clinic_key.id,
          "notice_id" => notice.id,
        )
      end

      it "logs it, and tells your team" do
        result

        expect(UserHistory.where(custom_type: "apim_key_suspended").sole).to have_attributes(
          acting_user:,
          details: include("free-clinic").and(include("reason: #{notice.reason}")),
        )
        expect(colleague.notifications.sole.data_hash).to include(
          "kind" => "team.not_needed",
          "username" => acting_user.username,
        )
      end

      it "doesn't need the latest figures" do
        freeze_time 1.day.from_now

        expect(result).to run_successfully
      end
    end

    context "when they were asked by email" do
      let(:email) { "it@clinic.example" }
      let(:token) { idle_check.token }
      let(:dependencies) { { guardian: Guardian.new } }

      before { clinic_key.update!(user: nil) }

      it "doesn't need them to log in" do
        expect(result).to run_successfully
        expect(notice.user).to eq(Discourse.system_user)
        expect(colleague.notifications.sole.data_hash).to include("kind" => "team.not_needed")
        expect(colleague.notifications.sole.data_hash).not_to have_key("username")
      end

      it "tells them by email" do
        result

        expect(Jobs::DiscourseApim::MessageOwner.jobs).to be_empty
        expect(Jobs::DiscourseApim::EmailRetired.jobs.sole["args"].first).to include(
          "idle_check_id" => idle_check.id,
        )
      end

      it "tells whoever has it here as well, if they've joined since" do
        clinic_key.update!(user: acting_user)
        result

        expect(Jobs::DiscourseApim::EmailRetired.jobs.size).to eq(1)
        expect(Jobs::DiscourseApim::MessageOwner.jobs.sole["args"].first).to include(
          "about" => "retired",
        )
      end
    end

    context "when your team wants to turn it off because nobody's answered" do
      let(:options) { { unanswered: true } }
      let(:dependencies) { { guardian: admin.guardian } }

      it "waits for the date they were given" do
        expect(result).to fail_a_policy(:still_waiting)
      end

      context "when that's gone" do
        before { idle_check.update!(due_on: Date.new(2026, 12, 24)) }

        it "says so" do
          expect(result).to run_successfully
          expect(state_in_azure).to eq("suspended")
          expect(idle_check.reload).to be_unanswered
          expect(notice).to have_attributes(
            user: admin,
            reason:
              "Nobody's been using it, and we hadn't heard by 24 December that it's still needed.",
          )
        end

        it "tells its owner, but not your team, who are told about all of them together" do
          result

          expect(Jobs::DiscourseApim::MessageOwner.jobs.sole["args"].first).to include(
            "about" => "retired",
          )
          expect(colleague.notifications).to be_empty
        end

        it "doesn't if we don't have the latest figures, as somebody could be using it" do
          freeze_time 3.hours.from_now

          expect(result).to fail_a_policy(:usage_is_up_to_date)
          expect(state_in_azure).to eq("active")
        end
      end
    end
  end
end
