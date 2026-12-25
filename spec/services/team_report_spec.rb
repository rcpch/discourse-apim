# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::TeamReport do
  let(:azure) { FakeAzure.new }

  fab!(:admin)

  before do
    freeze_time Time.utc(2026, 12, 22, 9) # a Tuesday
    set_up_apim
    %w[clinic council app].each { |id| azure.add_account(id, email: "it@#{id}.example") }
    sync
    # Last week was the 14th to the 20th
    add_calls("free-clinic", [2, 8], 100)
    add_calls("free-clinic", [1, 9], 60)
    add_calls("free-council", 9, 40)
    add_calls("free-app", 3, 9000)
    key("free-app").update!(arrangement: "ours")
  end

  def report(frequency = "weekly")
    described_class.new(admin.guardian, frequency)
  end

  it "compares the last whole week with the one before, for everyone but you" do
    add_usage(key("free-council"), Time.utc(2026, 12, 15), hourly: false, success: 6, blocked: 3)

    expect(report).to have_attributes(
      calls: 9209,
      previous_calls: 100,
      rejected: 3,
      keys: 3,
      biggest: [[key("free-clinic"), 200, 60], [key("free-council"), 9, 40]],
      started: [],
      stopped: [],
    )
  end

  it "says who's started and stopped" do
    expect(report).to have_attributes(started: [], stopped: [key("free-council")])

    key("free-clinic").usages.where(starts_at: ...Time.utc(2026, 12, 14)).delete_all
    expect(report.started).to eq([key("free-clinic")])

    # However long ago it was
    add_calls("free-clinic", 300, 1)
    expect(report.started).to be_empty
  end

  it "doesn't guess when the logs don't go back far enough" do
    PluginStore.set("discourse-apim", "known_from", 9.days.ago.iso8601)

    expect(report).to have_attributes(
      calls: 9200,
      previous_calls: nil,
      biggest: [[key("free-clinic"), 200, nil]],
      started: [],
      stopped: [],
    )
  end

  it "says how each API did, starting with any that had problems then" do
    azure.add_api("maps", path: "maps")
    azure.add_api("tides", path: "tides")
    DiscourseApim::Sync.new.catalogue
    add_api_usage(2..8, calls: 1000, failed: 1)
    # Before, after and on the last day
    add_api_usage(1, calls: 1000, failed: 500, keys_failed: 4)
    add_api_usage(9, api: "maps", failed: 50, keys_failed: 4)
    add_api_usage([0, 3, 4], api: "maps")
    add_api_usage(2, api: "maps", failed: 25, keys_failed: 4)
    add_api_usage(9, api: "tides")

    maps, growth = report.apis
    expect(report.apis.size).to eq(2)
    expect(maps.first.name).to eq("Maps API")
    expect(maps.second).to have_attributes(calls: 300, failed: 25)
    expect(maps.third.sole).to have_attributes(from: Date.new(2026, 12, 20), current?: false)
    expect(growth.first.name).to eq("Growth API")
    expect(growth.second).to have_attributes(calls: 7000, failed: 7)
    expect(growth.third).to be_empty
  end

  it "says who to contact now, and how many you need to ask about" do
    add_blocked("free-clinic", 1, 5)
    azure.add_account("old", email: "it@old.example", product: "old", scope: "/")
    sync
    add_calls("old-old", 1, 300)

    expect(report("monthly").to_contact.map(&:first)).to eq([key("free-clinic")])
    expect(report("monthly").to_contact.sole.last).to start_with("5 calls were blocked on 1 day")
    expect(report("monthly").unrecorded).to eq(1)
  end
end
