# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe DiscourseApim::Key::BulkAskForReplacement do
  describe described_class::Contract, type: :model do
    subject(:contract) { described_class.new(key_ids: [1], due_on:, reason: " It's old \n") }

    let(:due_on) { Date.new(2027, 1, 22) }

    before { freeze_time Time.utc(2026, 12, 28, 14, 30) }

    it { is_expected.to validate_presence_of(:key_ids) }
    it { is_expected.to validate_presence_of(:reason) }
    it { is_expected.to validate_length_of(:reason).is_at_most(1000) }
    it { is_expected.to be_valid }

    context "when that wouldn't leave them any time" do
      let(:due_on) { Date.new(2026, 12, 28) }

      it { is_expected.not_to be_valid }
    end
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:acting_user) { Fabricate(:admin, email: "sam@team.example") }
    fab!(:jo) { Fabricate(:user, email: "jo@clinic.example") }
    fab!(:lee) { Fabricate(:user, email: "lee@ward.example") }

    let(:azure) { FakeAzure.new }
    let(:clinic_keys) { [key("free-clinic"), key("paid-clinic")] }
    let(:ward_key) { key("free-ward") }
    let(:params) { { key_ids:, due_on: "2027-01-22", reason: "It's old.", new_spare: true } }
    let(:key_ids) { [*clinic_keys, ward_key].map(&:id).join(",") }
    let(:dependencies) { { guardian: acting_user.guardian } }
    let(:jobs) { Jobs::DiscourseApim::AskForReplacement.jobs }
    let(:notices) { DiscourseApim::OwnerNotice.open }

    before do
      freeze_time Time.utc(2026, 12, 28, 14, 30)
      set_up_apim
      %w[free paid].each { |product| azure.add_account("clinic", email: jo.email, product:) }
      azure.add_account("ward", email: lee.email)
      azure.add_account("council", email: "it@council.example")
      sync
    end

    context "when the contract isn't valid" do
      let(:key_ids) { "" }

      it { is_expected.to fail_a_contract }
    end

    context "when they can change the dashboard, but aren't an admin or moderator" do
      fab!(:acting_user, :user)
      fab!(:team) { Fabricate(:group, users: [acting_user]) }

      before do
        SiteSetting.discourse_apim_dashboard_groups = team.id.to_s
        SiteSetting.discourse_apim_manager_groups = team.id.to_s
      end

      it { is_expected.to fail_a_policy(:can_message_customers) }
    end

    context "when none of them can be asked" do
      let(:key_ids) { [key("free-council").id, *clinic_keys.map(&:id), ward_key.id] }

      before do
        clinic_keys.first.update!(state: "suspended")
        clinic_keys.last.update!(arrangement: "ours")
        ward_key.notices.replacement_due.create!(
          reason: "It's old",
          due_on: 1.week.from_now,
          user: acting_user,
        )
      end

      it "leaves out ones with no owner, or that are off, your own or already asked about" do
        expect(result).to fail_to_find_a_model(:keys)
        expect(jobs).to be_empty
      end
    end

    context "when only your team can see one" do
      before { ward_key.update!(user: acting_user) }

      it "leaves it out, as the customer wouldn't hear" do
        result
        expect(notices.pluck(:key_id)).to match_array(clinic_keys.map(&:id))
      end
    end

    context "when somebody has already started replacing theirs" do
      before { ward_key.update!(replacing_since: 1.day.ago) }

      it "leaves it out, as their new one could have been seen too" do
        result
        expect(notices.pluck(:key_id)).to match_array(clinic_keys.map(&:id))
      end
    end

    context "when the date has gone since they were last asked" do
      let(:key_ids) { [ward_key.id] }

      before do
        ward_key.notices.replacement_due.create!(
          reason: "It's old",
          due_on: Date.new(2026, 12, 20),
          user: acting_user,
        )
      end

      it "asks again, with the new date" do
        expect(result).to run_successfully
        expect(notices.sole.due_on).to eq(Date.new(2027, 1, 22))
      end
    end

    context "with several customers" do
      it { is_expected.to run_successfully }

      it "changes nothing in Azure" do
        result
        expect(azure.replaced).to be_empty
      end

      it "keeps what was asked for each key" do
        result

        expect(notices.pluck(:key_id)).to match_array([*clinic_keys, ward_key].map(&:id))
        expect(notices).to all(
          have_attributes(
            kind: "replacement_due",
            due_on: Date.new(2027, 1, 22),
            reason: "It's old.",
            new_spare: true,
            user: acting_user,
          ),
        )
      end

      it "sends each of them one message about all of their keys" do
        result

        expect(jobs.map { |job| job["args"].first["notice_ids"] }).to contain_exactly(
          match_array(notices.where(key: clinic_keys).pluck(:id)),
          notices.where(key: ward_key).pluck(:id),
        )
      end

      it "logs each key" do
        result

        logs = UserHistory.where(custom_type: "apim_key_replacement_requested")
        expect(logs.pluck(:details)).to contain_exactly(
          include("free-clinic"),
          include("paid-clinic"),
          include("free-ward").and(include("due_on: 2027-01-22")),
        )
      end
    end
  end
end
