# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe DiscourseApim::Key::ReplaceUnused do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:key_ids) }
    it { is_expected.to validate_presence_of(:reason) }
    it { is_expected.to validate_length_of(:reason).is_at_most(1000) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:acting_user, :admin)

    let(:azure) { FakeAzure.new }
    let(:params) { { key_ids:, reason: "They might not be safe." } }
    let(:key_ids) { %w[clinic council school].map { |name| key("free-#{name}").id } }
    let(:dependencies) { { guardian: acting_user.guardian } }
    let(:jobs) { Jobs::DiscourseApim::ReplaceKeys.jobs }

    before do
      freeze_time Time.utc(2026, 12, 28, 14, 30)
      set_up_apim
      %w[clinic council school].each do |name|
        azure.add_account(name, email: "it@#{name}.example", created: "2025-03-01T09:00:00Z")
      end
      azure.record("free-school", 1.hour.ago, success: 5)
      sync
      DiscourseApim::Sync.stubs(:known_from).returns(Time.utc(2025, 6, 1))
    end

    context "when the contract isn't valid" do
      let(:key_ids) { [] }

      it { is_expected.to fail_a_contract }
    end

    context "when they aren't an admin or moderator" do
      fab!(:acting_user, :user)

      it { is_expected.to fail_a_policy(:can_message_customers) }
    end

    context "when we don't have the latest figures" do
      before { freeze_time 3.hours.from_now }

      it { is_expected.to fail_a_policy(:usage_is_up_to_date) }
    end

    context "when they've all been used" do
      let(:key_ids) { [key("free-school").id] }

      it { is_expected.to fail_to_find_a_model(:keys) }
    end

    context "when nobody's used some of them for a year" do
      it { is_expected.to run_successfully }

      it "replaces those in the background, and leaves the others" do
        result

        expect(azure.replaced).to be_empty
        expect(jobs.sole["args"].first).to include(
          "user_id" => acting_user.id,
          "key_ids" => [key("free-clinic").id, key("free-council").id],
          "reason" => "They might not be safe.",
        )
      end
    end

    context "when there's an API key in the reason" do
      let(:params) { { key_ids:, reason: "Is it #{azure.secret("free-clinic")}?" } }

      before { DiscourseApim::Fingerprints.new.update }

      it "leaves that out" do
        result
        expect(jobs.sole["args"].first["reason"]).to eq("Is it [API key removed]?")
      end
    end
  end
end
