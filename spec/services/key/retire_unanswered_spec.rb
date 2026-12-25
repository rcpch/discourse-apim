# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe DiscourseApim::Key::RetireUnanswered do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:key_ids) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:acting_user, :admin)

    let(:azure) { FakeAzure.new }
    let(:names) { %w[clinic council ward school] }
    let(:params) { { key_ids: } }
    let(:key_ids) { names.map { |name| key("free-#{name}").id } }
    let(:dependencies) { { guardian: acting_user.guardian } }
    let(:jobs) { Jobs::DiscourseApim::RetireKeys.jobs }

    before do
      freeze_time Time.utc(2026, 12, 25, 14, 30)
      set_up_apim
      names.each { |name| azure.add_account(name, email: "it@#{name}.example") }
      azure.record("free-school", 1.hour.ago, success: 5)
      sync
      {
        "clinic" => "2026-12-20",
        "council" => "2026-12-24",
        "ward" => "2026-12-25",
      }.each do |name, due_on|
        ask_if_needed(key("free-#{name}"), by: acting_user, email: "it@#{name}.example", due_on:)
      end
    end

    context "when the contract isn't valid" do
      let(:key_ids) { [] }

      it { is_expected.to fail_a_contract }
    end

    context "when they can't change the dashboard" do
      fab!(:acting_user, :user)

      it { is_expected.to fail_a_policy(:can_manage_keys) }
    end

    context "when we don't have the latest figures" do
      before { freeze_time 3.hours.from_now }

      it { is_expected.to fail_a_policy(:usage_is_up_to_date) }
    end

    context "when they've all answered since they were chosen" do
      before { DiscourseApim::IdleCheck.find_each { |idle_check| idle_check.resolve("kept") } }

      it { is_expected.to fail_to_find_a_model(:keys) }
    end

    context "when the date has gone for some of them" do
      it { is_expected.to run_successfully }

      it "turns those off in the background, and leaves the others" do
        expect { result }.not_to change { azure.subscriptions.deep_dup }
        expect(jobs.sole["args"].first).to include(
          "user_id" => acting_user.id,
          "key_ids" => contain_exactly(key("free-clinic").id, key("free-council").id),
        )
      end
    end
  end
end
