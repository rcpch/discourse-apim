# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe DiscourseApim::Key::AskForReplacement do
  describe described_class::Contract, type: :model do
    subject(:contract) { described_class.new(key_id: 1, reason: "It's an old one", due_on:) }

    let(:due_on) { Date.new(2027, 1, 22) }

    before { freeze_time Time.utc(2026, 12, 25, 9) }

    it { is_expected.to validate_presence_of(:key_id) }
    it { is_expected.to validate_presence_of(:reason) }
    it { is_expected.to validate_length_of(:reason).is_at_most(1000) }
    it { is_expected.to be_valid }

    context "when there's no date" do
      let(:due_on) { nil }

      it { is_expected.not_to be_valid }
    end

    context "when that wouldn't leave them any time" do
      let(:due_on) { Date.new(2026, 12, 25) }

      it { is_expected.not_to be_valid }
    end
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:acting_user, :admin)
    fab!(:jo) { Fabricate(:user, email: "jo@clinic.example") }

    let(:azure) { FakeAzure.new }
    let(:clinic_key) { key("free-clinic") }
    let(:params) { { key_id:, due_on:, reason: } }
    let(:key_id) { clinic_key.id }
    let(:due_on) { "2027-01-22" }
    let(:reason) { "We're replacing every key made before 2025." }
    let(:dependencies) { { guardian: acting_user.guardian } }
    let(:notice) { DiscourseApim::OwnerNotice.open.sole }

    before do
      freeze_time Time.utc(2026, 12, 25, 9)
      set_up_apim
      azure.add_account("clinic", email: jo.email)
      sync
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

    context "when nobody here has it" do
      before { clinic_key.update!(user: nil) }

      it { is_expected.to fail_a_policy(:key_has_owner) }
    end

    context "when everything's ok" do
      it { is_expected.to run_successfully }

      it "changes nothing in Azure" do
        expect { result }.not_to change { [azure.replaced.dup, azure.subscriptions.deep_dup] }
      end

      it "keeps the date and the reason, for its owner to see" do
        result

        expect(notice).to have_attributes(
          key: clinic_key,
          user: acting_user,
          kind: "replacement_due",
          due_on: Date.new(2027, 1, 22),
          reason: "We're replacing every key made before 2025.",
        )
      end

      it "asks its owner" do
        expect { result }.to change { Jobs::DiscourseApim::MessageOwner.jobs.size }.by(1)
        expect(Jobs::DiscourseApim::MessageOwner.jobs.last["args"].first).to include(
          "about" => "replacement_due",
          "key_id" => clinic_key.id,
          "notice_id" => notice.id,
        )
      end

      it "logs it" do
        result
        log = UserHistory.where(custom_type: "apim_key_replacement_requested").sole

        expect(log).to have_attributes(
          acting_user:,
          details: include("due_on: 2027-01-22").and(include("reason: #{reason}")),
        )
      end
    end

    context "when they've already been asked" do
      before do
        clinic_key.notices.replacement_due.create!(
          reason: "It's an old one",
          due_on: Date.new(2026, 12, 20),
          user: acting_user,
        )
      end

      it "asks them again, with the new date and reason" do
        expect { result }.to change { Jobs::DiscourseApim::MessageOwner.jobs.size }.by(1)
        expect(notice).to have_attributes(due_on: Date.new(2027, 1, 22), reason:)
      end
    end
  end
end
