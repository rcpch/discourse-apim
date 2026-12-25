# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe DiscourseApim::Key::Keep do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:key_id) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:admin)
    fab!(:colleague, :admin)
    fab!(:team) { Fabricate(:group, users: [admin, colleague]) }
    fab!(:acting_user) { Fabricate(:user, email: "jo@clinic.example") }

    let(:azure) { FakeAzure.new }
    let(:clinic_key) { key("free-clinic") }
    let(:params) { { key_id:, token: } }
    let(:key_id) { clinic_key.id }
    let(:token) { nil }
    let(:dependencies) { { guardian: acting_user.guardian } }
    let(:idle_check) { ask_if_needed(clinic_key, by: admin) }

    before do
      set_up_apim
      SiteSetting.discourse_apim_team_group = team.id
      azure.add_account("clinic", email: acting_user.email)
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

      context "with the link that its owner was emailed" do
        let(:token) { idle_check.token }

        it { is_expected.to run_successfully }
      end

      context "with somebody else's link" do
        let(:token) { "0123456789abcdef" }

        it { is_expected.to fail_to_find_a_model(:idle_check) }
      end
    end

    context "when it's for one of your team to say" do
      let(:dependencies) { { guardian: admin.guardian } }

      it { is_expected.to run_successfully }
    end

    context "when somebody's already answered" do
      before { idle_check.resolve("kept") }

      it { is_expected.to fail_a_policy(:can_still_answer) }
    end

    context "when it's waiting for an answer" do
      it { is_expected.to run_successfully }

      it "stops your team asking again for a year" do
        freeze_time

        expect { result }.to change { idle_check.reload.outcome }.from(nil).to("kept")
        expect(idle_check.resolved_at).to eq_time(Time.now)
      end

      it "changes nothing in Azure" do
        expect { result }.not_to change { azure.subscriptions.deep_dup }
      end

      it "logs it, and doesn't interrupt your team" do
        result

        expect(UserHistory.where(custom_type: "apim_key_still_needed").sole).to have_attributes(
          acting_user:,
          details: include("free-clinic"),
        )
        expect(colleague.notifications).to be_empty
      end

      context "with a link, and without logging in" do
        let(:token) { idle_check.token }
        let(:dependencies) { { guardian: Guardian.new } }

        it "logs that nobody here did it" do
          expect(result).to run_successfully
          expect(UserHistory.where(custom_type: "apim_key_still_needed").sole).to have_attributes(
            acting_user: Discourse.system_user,
          )
        end
      end
    end

    context "when it's been turned off because nobody answered" do
      let(:notice) { clinic_key.notices.suspended.create!(reason: "Unused", user: admin) }

      before do
        azure.change_subscription_state(sid: "free-clinic", state: "suspended")
        clinic_key.update!(state: "suspended")
        idle_check.resolve("unanswered", notice:)
      end

      it { is_expected.to run_successfully }

      it "turns it back on in Azure" do
        expect { result }.to change { state_in_azure }.from("suspended").to("active")
      end

      it "turns it back on here too, and stops saying why it was off" do
        freeze_time
        result

        expect(clinic_key.reload).to have_attributes(
          state: "active",
          state_changed_at: eq_time(Time.now),
          notice: nil,
        )
        expect(notice.reload.resolved_at).to eq_time(Time.now)
      end

      it "counts as still needing it" do
        expect { result }.to change { idle_check.reload.outcome }.to("kept")
      end

      it "logs both, and tells your team" do
        result

        expect(UserHistory.where(acting_user:).pluck(:custom_type)).to contain_exactly(
          "apim_key_reactivated",
          "apim_key_still_needed",
        )
        expect(colleague.notifications.sole.data_hash).to include(
          "kind" => "team.still_needed",
          "username" => acting_user.username,
          "path" => "/apim?key=#{clinic_key.id}",
        )
      end

      context "when your team has turned it off again since, for another reason" do
        before do
          clinic_key.notices.suspended.resolve
          clinic_key.notices.suspended.create!(reason: "Unpaid", user: admin)
        end

        it { is_expected.to fail_a_policy(:can_still_answer) }
      end

      context "when Azure won't turn it back on" do
        before do
          azure.stubs(:change_subscription_state).raises(
            DiscourseApim::AzureApim::Error.new("Not now"),
          )
        end

        it { is_expected.to fail_with_exception(DiscourseApim::AzureApim::Error) }

        it "changes nothing, so that they can try again" do
          expect { result }.not_to change {
            [clinic_key.reload.attributes, idle_check.reload.attributes]
          }
        end
      end
    end
  end
end
