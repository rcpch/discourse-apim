# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe DiscourseApim::Key::Replace do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:key_id) }
    it { is_expected.to validate_presence_of(:reason) }
    it { is_expected.to validate_length_of(:reason).is_at_most(1000) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:acting_user, :admin)
    fab!(:jo) { Fabricate(:user, email: "jo@clinic.example") }

    let(:azure) { FakeAzure.new }
    let(:clinic_key) { key("free-clinic") }
    let(:params) { { key_id:, reason: } }
    let(:key_id) { clinic_key.id }
    let(:reason) { "It was on a public website." }
    let(:dependencies) { { guardian: acting_user.guardian } }
    let(:notice) { DiscourseApim::OwnerNotice.open.sole }

    before do
      set_up_apim
      azure.add_account("clinic", email: jo.email)
      sync
      DiscourseApim::Fingerprints.new.update
    end

    context "when the contract isn't valid" do
      let(:reason) { "" }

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

    context "when it's been turned off" do
      before { clinic_key.update!(state: "suspended") }

      it { is_expected.to fail_a_policy(:key_is_working) }
    end

    context "when Azure won't replace it" do
      before { azure.stubs(:replace_key).raises(DiscourseApim::AzureApim::Error.new("Not now")) }

      it { is_expected.to fail_with_exception(DiscourseApim::AzureApim::Error) }

      it "changes nothing, and tells nobody" do
        expect { result }.not_to change { clinic_key.reload.attributes }
        expect(DiscourseApim::OwnerNotice.count).to eq(0)
        expect(Jobs::DiscourseApim::MessageOwner.jobs).to be_empty
      end
    end

    context "when everything's ok" do
      it { is_expected.to run_successfully }

      it "replaces the spare before the one they're using, as they might have used either" do
        expect { result }.to change { azure.replaced }.to(
          [%w[free-clinic secondary], %w[free-clinic primary]],
        )
      end

      it "gives them the new one" do
        result

        expect(clinic_key.reload).to have_attributes(
          active_slot: "secondary",
          replacing_since: nil,
          # So that the next update looks at them again
          fingerprints: [],
          fingerprinted_at: nil,
        )
      end

      it "keeps the reason, for its owner to see" do
        result

        expect(notice).to have_attributes(
          key: clinic_key,
          user: acting_user,
          kind: "replaced",
          reason: "It was on a public website.",
        )
      end

      it "tells its owner" do
        expect { result }.to change { Jobs::DiscourseApim::MessageOwner.jobs.size }.by(1)
        expect(Jobs::DiscourseApim::MessageOwner.jobs.last["args"].first).to include(
          "about" => "replaced",
          "key_id" => clinic_key.id,
          "notice_id" => notice.id,
        )
      end

      it "logs it" do
        result

        expect(UserHistory.where(custom_type: "apim_key_replaced").sole).to have_attributes(
          acting_user:,
          details:
            include("turned_off: primary").and(include("reason: It was on a public website.")),
        )
      end

      it "tells the rest of the team" do
        colleague = Fabricate(:admin)
        SiteSetting.discourse_apim_team_group =
          Fabricate(:group, users: [acting_user, colleague]).id
        result

        expect(acting_user.notifications).to be_empty
        expect(colleague.notifications.sole.data_hash).to include("kind" => "team.replaced_by")
      end

      it "stops warning that it's been posted, whichever of its two keys that was" do
        spare = DiscourseApim::Fingerprints.of(azure.secret("free-clinic", "secondary"))
        details = { fingerprint: spare, seen: true, at: Time.now.iso8601 }
        DiscourseApim::Alert.raise_once(clinic_key, "leaked", Date.current.iso8601, details)

        expect { result }.to change { clinic_key.alerts.open.count }.to(0)
      end
    end

    context "when they've started replacing it themselves" do
      before do
        clinic_key.update!(replacing_since: 1.day.ago)
        clinic_key.notices.replacement_due.create!(
          reason: "It's an old one",
          due_on: 1.week.from_now,
          user: acting_user,
        )
      end

      it "leaves the new one alone, as they've already been given it" do
        expect { result }.to change { azure.replaced }.to([%w[free-clinic primary]])
        expect(clinic_key.reload).to have_attributes(
          active_slot: "secondary",
          replacing_since: nil,
          fingerprints: [DiscourseApim::Fingerprints.of(azure.secret("free-clinic", "secondary"))],
        )
      end

      it "stops asking them to" do
        result

        expect(notice).to be_replaced
      end
    end
  end
end
