# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::ApiHealthReport do
  subject(:report) { described_class.new }

  before do
    freeze_time Time.utc(2026, 12, 24, 14, 30)
    { "growth" => "Growth API", "maps" => "Maps", "tides" => "Tides" }.each do |azure_id, name|
      DiscourseApim::Api.create!(azure_id:, name:)
    end
  end

  describe "#apis" do
    it "starts with any that have a problem, then the ones with the most calls this week" do
      add_api_usage(0..6, api: "maps", calls: 100)
      add_api_usage([0, 7], api: "tides", calls: 300)
      add_api_usage(0, calls: 50, failed: 25, keys_failed: 4)

      expect(report.apis.map { |health| health.api.name }).to eq(["Growth API", "Maps", "Tides"])
    end

    it "leaves out any that nobody's called for a year" do
      add_api_usage(365)
      add_api_usage(366, api: "maps")

      expect(report.apis.map { |health| health.api.name }).to eq(["Growth API"])
    end
  end

  describe "#problems" do
    it "starts with any that are still going on, however long ago they started" do
      add_api_usage(5..60, average_ms: 300)
      add_api_usage(1..4, average_ms: 900)
      add_api_usage(2, api: "maps", failed: 50, keys_failed: 4)
      add_api_usage(1, api: "maps")
      add_api_usage(30, api: "tides", failed: 50, keys_failed: 4)
      add_api_usage(0..29, api: "tides")

      expect(report.problems.map { |problem| problem.api.name }).to eq(
        ["Growth API", "Maps", "Tides"],
      )
    end
  end

  describe "#known_from" do
    it "is only there if there's less than a year of figures" do
      add_api_usage(364)
      expect(report.known_from).to eq(Date.new(2025, 12, 25))

      add_api_usage(365)
      expect(described_class.new.known_from).to be_nil
    end
  end

  describe "#failures_known" do
    it "is false if any of this week's figures came from Azure's reports" do
      add_api_usage(7, failed: nil, slow: nil)
      add_api_usage(1..6)
      add_api_usage(100, api: "maps", failed: nil, slow: nil)
      expect(report.failures_known).to eq(true)

      add_api_usage(0, failed: nil, slow: nil)
      expect(described_class.new.failures_known).to eq(false)
    end
  end

  describe "#csv_rows" do
    it "has a row for each API and day, leaving figures blank if they aren't known" do
      add_api_usage(1, calls: 200, failed: 3, slow: 7, average_ms: 41.6)
      add_api_usage(366)
      add_api_usage(2, api: "tides", calls: 5, failed: nil, slow: nil)

      expect(report.csv_rows).to eq(
        [
          [
            "Date (UTC)",
            "API",
            "Calls",
            "Failed (5xx, or gave up after 10 seconds)",
            "Took a second or more",
            "Average time in ms",
          ],
          [Date.new(2026, 12, 23), "Growth API", 200, 3, 7, 42],
          [Date.new(2026, 12, 22), "Tides", 5, nil, nil, 40],
        ],
      )
    end
  end
end
