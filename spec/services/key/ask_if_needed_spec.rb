# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe DiscourseApim::Key::AskIfNeeded do
  describe described_class::Contract, type: :model do
    subject(:contract) { described_class.new(key_ids: [1], due_on:, message: "  It's a spare \n") }

    let(:due_on) { Date.new(2027, 1, 22) }

    before { freeze_time Time.utc(2026, 12, 25, 14, 30) }

    it { is_expected.to validate_presence_of(:key_ids) }
    it { is_expected.to validate_length_of(:message).is_at_most(1000) }
    it { is_expected.to be_valid }

    it "takes any spaces off the message" do
      contract.valid?
      expect(contract.message).to eq("It's a spare")
    end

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
    let(:clinic_keys) { [key("free-clinic"), key("paid-clinic")] }
    let(:council_key) { key("free-council") }
    let(:params) { { key_ids:, due_on: "2027-01-22", message: } }
    let(:key_ids) { [*clinic_keys, council_key].map(&:id) }
    let(:message) { "We're having a tidy-up." }
    let(:dependencies) { { guardian: acting_user.guardian } }
    let(:jobs) { Jobs::DiscourseApim::AskIfNeeded.jobs }

    before do
      freeze_time Time.utc(2026, 12, 25, 14, 30)
      set_up_apim
      %w[free paid].each { |product| azure.add_account("clinic", email: jo.email, product:) }
      azure.add_account("council", email: "it@council.example")
      azure.add_account("school", email: "it@school.example")
      azure.record("free-school", 1.hour.ago, success: 5)
      sync
    end

    context "when the contract isn't valid" do
      let(:key_ids) { [] }

      it { is_expected.to fail_a_contract }
    end

    context "when they can change the dashboard, but aren't an admin or moderator" do
      fab!(:acting_user, :user)
      fab!(:team) { Fabricate(:group, users: [acting_user]) }

      before do
        SiteSetting.discourse_apim_dashboard_groups = team.id.to_s
        SiteSetting.discourse_apim_manager_groups = team.id.to_s
      end

      it "doesn't let them message lots of customers" do
        expect(acting_user.guardian.can_manage_apim?).to eq(true)
        expect(result).to fail_a_policy(:can_message_customers)
      end
    end

    context "when we don't have the latest figures" do
      before { freeze_time 3.hours.from_now }

      it { is_expected.to fail_a_policy(:usage_is_up_to_date) }
    end

    context "when they've all been used, or asked about, since they were chosen" do
      before do
        clinic_keys.each { |key| key.update!(last_called_at: 1.hour.ago) }
        ask_if_needed(council_key, by: acting_user)
      end

      it { is_expected.to fail_to_find_a_model(:holders) }
    end

    context "when some of them have been used since they were chosen" do
      before { clinic_keys.first.update!(last_called_at: 1.hour.ago) }

      it "only asks about the others" do
        expect(result).to run_successfully
        expect(DiscourseApim::IdleCheck.pluck(:key_id)).to contain_exactly(
          clinic_keys.last.id,
          council_key.id,
        )
      end
    end

    context "with several customers" do
      it { is_expected.to run_successfully }

      it "changes nothing in Azure" do
        expect { result }.not_to change { azure.subscriptions.deep_dup }
      end

      it "waits for an answer about each key" do
        result

        expect(DiscourseApim::IdleCheck.all).to all(
          have_attributes(user: acting_user, due_on: Date.new(2027, 1, 22), outcome: nil),
        )
        expect(DiscourseApim::IdleCheck.pluck(:key_id, :email)).to contain_exactly(
          [clinic_keys.first.id, nil],
          [clinic_keys.last.id, nil],
          [council_key.id, "it@council.example"],
        )
      end

      it "asks each of them once, about all of their keys" do
        result

        tokens = clinic_keys.map { |key| key.idle_check.token }.uniq
        expect(tokens.size).to eq(1)
        expect(jobs.map { |job| job["args"].first }).to contain_exactly(
          include("token" => tokens.first, "message" => "We're having a tidy-up."),
          include("token" => council_key.idle_check.token, "message" => "We're having a tidy-up."),
        )
      end

      it "logs each key, without anyone's email address" do
        result

        logs = UserHistory.where(custom_type: "apim_asked_if_key_needed")
        expect(logs.pluck(:details)).to contain_exactly(
          include("free-clinic").and(include("due_on: 2027-01-22")),
          include("paid-clinic"),
          include("free-council"),
        )
        expect(logs).to all(have_attributes(acting_user:, details: exclude("@")))
      end
    end

    context "when a group with a shared mailbox has one" do
      fab!(:ward) { Fabricate(:group, users: [jo]) }

      let(:key_ids) { [council_key.id] }
      let(:mailbox) do
        DiscourseApim::Recipient.create!(
          email: "integrations@ward.example",
          owner_group: ward,
          frequency: "monthly",
          confirmed_at: Time.now,
        )
      end

      before do
        council_key.update!(group: ward)
        mailbox
      end

      it "asks there too, as everyone in the group could have left" do
        result

        expect(jobs.map { |job| job["args"].first["mailbox_id"] }).to contain_exactly(
          nil,
          mailbox.id,
        )
      end

      it "doesn't if they've turned off its emails" do
        mailbox.update!(frequency: "never")
        result

        expect(jobs.sole["args"].first).not_to have_key("mailbox_id")
      end
    end

    context "when there's an API key in the message" do
      let(:message) { "Is anything still using #{azure.secret("free-clinic")}?" }

      before { DiscourseApim::Fingerprints.new.update }

      it "leaves that out" do
        result

        expect(jobs.map { |job| job["args"].first["message"] }.uniq).to eq(
          ["Is anything still using [API key removed]?"],
        )
      end
    end

    context "with the key IDs as text, which is how the page sends them" do
      let(:key_ids) { "#{clinic_keys.first.id},#{council_key.id}" }

      it "asks about those keys" do
        result

        expect(DiscourseApim::IdleCheck.pluck(:key_id)).to contain_exactly(
          clinic_keys.first.id,
          council_key.id,
        )
      end
    end
  end
end
