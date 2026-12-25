# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::ApiHealth do
  fab!(:api) { DiscourseApim::Api.create!(azure_id: "growth", name: "Growth API") }

  before { freeze_time Time.utc(2026, 12, 24, 14, 30) }

  # Going by the figures there are now
  def health
    described_class.for([api])["growth"]
  end

  def days_ago(number)
    Date.new(2026, 12, 24) - number
  end

  describe "#status" do
    it "is slow once calls have taken twice as long as usual for three days" do
      add_api_usage(4..60, average_ms: 300)
      add_api_usage(2..3, average_ms: 600)
      expect(health.status).to eq("working")

      add_api_usage(1, average_ms: 600)
      expect(health.status).to eq("slow")
      expect(health.problem).to have_attributes(
        from: days_ago(3),
        to: days_ago(1),
        average_ms: 600,
        usual_ms: 300,
      )
    end

    it "is working if they've taken a bit longer than usual" do
      add_api_usage(4..60, average_ms: 300)
      add_api_usage(1..3, average_ms: 599)

      expect(health.status).to eq("working")
    end

    it "is working if they're still quick" do
      add_api_usage(4..60, average_ms: 40)
      add_api_usage(1..3, average_ms: 499)

      expect(health.status).to eq("working")
    end

    it "is working if they always take that long" do
      add_api_usage(0..60, average_ms: 4000)

      expect(health.status).to eq("working")
    end

    it "waits for today to be over before saying that it's slow, or that it isn't any more" do
      add_api_usage(3..60, average_ms: 300)
      add_api_usage(0..2, average_ms: 900)
      expect(health.status).to eq("working")

      freeze_time 1.day.from_now
      add_api_usage(0, average_ms: 300)
      expect(health.status).to eq("slow")

      freeze_time 1.day.from_now
      expect(health.status).to eq("working")
    end

    it "takes no notice of days with hardly any calls" do
      add_api_usage(5..60, average_ms: 300)
      add_api_usage([1, 2, 4], average_ms: 900)
      add_api_usage(3, average_ms: 20, calls: 19)
      expect(health.status).to eq("slow")

      DiscourseApim::ApiUsage.where(date: days_ago(2)).update_all(calls: 19)
      expect(health.status).to eq("working")
    end

    it "is failing if enough calls have, for enough keys, even if that's only today" do
      add_api_usage(1..60)
      today = DiscourseApim::ApiUsage.create!(api_azure_id: "growth", date: days_ago(0), calls: 0)

      {
        { calls: 400, failed: 20, keys_used: 5, keys_failed: 1 } => "failing",
        { calls: 401, failed: 20, keys_used: 5, keys_failed: 1 } => "working",
        { calls: 100, failed: 19, keys_used: 5, keys_failed: 1 } => "working",
        { calls: 400, failed: 20, keys_used: 6, keys_failed: 1 } => "working",
      }.each do |figures, status|
        today.update!(average_ms: 40, **figures)
        expect(health.status).to eq(status), figures.to_s
      end
    end

    it "is working again as soon as calls stop failing" do
      add_api_usage(1, failed: 50, keys_failed: 4)
      add_api_usage(2..60)
      expect(health.status).to eq("failing")

      add_api_usage(0, calls: 20)
      expect(health).to have_attributes(status: "working", problem: nil)
    end

    it "says they're failing, rather than slow, if it's both" do
      add_api_usage(4..60, average_ms: 300)
      add_api_usage(1..3, average_ms: 900, failed: 50, keys_failed: 4)

      expect(health.status).to eq("failing")
      expect(health.current_problems.map(&:kind)).to eq(%w[failing slow])
    end

    it "can't be compared until there are four weeks of figures, but can still be failing" do
      add_api_usage(1..27)
      expect(health).to have_attributes(status: "unknown", usual_ms: nil)

      add_api_usage(28)
      expect(health).to have_attributes(status: "working", usual_ms: 40)

      DiscourseApim::ApiUsage.where(date: ...days_ago(5)).delete_all
      add_api_usage(0, failed: 50, keys_failed: 4)
      expect(health.status).to eq("failing")
    end

    it "forgets what it was doing a week ago" do
      add_api_usage(10..60, average_ms: 300)
      add_api_usage(7..9, average_ms: 900)
      expect(health.status).to eq("idle")

      add_api_usage(0..6, average_ms: 900, calls: 19)
      expect(health.status).to eq("unknown")
    end

    it "manages without knowing which calls failed" do
      unknown = { failed: nil, slow: nil, keys_used: nil, keys_failed: nil }
      add_api_usage(4..60, average_ms: 300, **unknown)
      add_api_usage(1..3, average_ms: 900, **unknown)

      expect(health.status).to eq("slow")
    end
  end

  describe "#usual_ms" do
    it "is its middle day over the last year, so a bad few weeks don't change it" do
      add_api_usage(366, average_ms: 5)
      add_api_usage(40..80, average_ms: 300)
      add_api_usage(1..39, average_ms: 9000)

      expect(health.usual_ms).to eq(300)
    end
  end

  describe "#problems" do
    it "has every one in the last year, with the latest first" do
      add_api_usage([*4..29, *32..50, *54..99, *101..300], average_ms: 300)
      add_api_usage(1..3, average_ms: 900)
      # Too short to matter
      add_api_usage(30..31, average_ms: 900)
      add_api_usage(51..53, average_ms: 1200)
      add_api_usage(100, average_ms: 300, calls: 200, failed: 50, keys_failed: 3)

      expect(
        health.problems.map do |problem|
          [problem.kind, problem.from, problem.to, problem.current?]
        end,
      ).to eq(
        [
          ["slow", days_ago(3), days_ago(1), true],
          ["slow", days_ago(53), days_ago(51), false],
          ["failing", days_ago(100), days_ago(100), false],
        ],
      )
      expect(health.problems.last).to have_attributes(
        calls: 200,
        failed: 50,
        keys_failed: 3,
        keys_used: 4,
      )
    end

    it "adds up all of its days, and says how many keys it affected on the worst" do
      add_api_usage(10, calls: 100, failed: 10, keys_used: 3, keys_failed: 1)
      add_api_usage(9, calls: 300, failed: 30, keys_used: 5, keys_failed: 4)
      add_api_usage(8, calls: 200, failed: 80, keys_used: 5, keys_failed: 2)

      expect(health.problems.sole).to have_attributes(
        from: days_ago(9),
        to: days_ago(8),
        calls: 500,
        failed: 110,
        keys_used: 5,
        keys_failed: 4,
      )
    end
  end

  describe ".problem_count" do
    it "is how many of your APIs have one now" do
      DiscourseApim::Api.create!(azure_id: "tides", name: "Tides")
      DiscourseApim::Api.create!(azure_id: "maps", name: "Maps")
      %w[growth tides].each { |id| add_api_usage(0, api: id, failed: 50, keys_failed: 4) }
      add_api_usage(5, api: "maps", failed: 50, keys_failed: 4)
      add_api_usage(4, api: "maps")

      expect(described_class.problem_count).to eq(2)
    end
  end
end
