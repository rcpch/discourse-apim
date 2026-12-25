# frozen_string_literal: true

require_relative "../../../support/fake_azure"

RSpec.describe DiscourseApim::Key::Policy::UsageIsUpToDate do
  subject(:policy) { described_class.new(Service::Base::Context.build) }

  let(:azure) { FakeAzure.new }

  before do
    freeze_time Time.utc(2026, 12, 25, 14, 30)
    set_up_apim
    azure.add_account("clinic", email: "it@clinic.example")
    azure.record("free-clinic", 1.day.ago, success: 5)
  end

  describe "#call" do
    subject(:result) { policy.call }

    it "is false before the first update" do
      expect(result).to eq(false)
    end

    it "is true once we have the latest figures" do
      sync

      expect(result).to eq(true)
    end

    it "is false if they're more than two hours old" do
      sync
      freeze_time 3.hours.from_now

      expect(result).to eq(false)
    end

    # Azure's logs are more likely to have stopped
    it "is false if nobody's made any calls for days" do
      freeze_time 5.days.from_now
      sync

      expect(result).to eq(false)
    end
  end

  describe "#reason" do
    it "says that we can't tell which keys are being used" do
      expect(policy.reason).to start_with("We can't tell which keys are being used")
    end
  end
end
