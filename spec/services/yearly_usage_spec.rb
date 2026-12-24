# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::YearlyUsage do
  let(:azure) { FakeAzure.new }

  before do
    freeze_time Time.utc(2026, 12, 24, 14, 30)
    SiteSetting.discourse_apim_year_start_month = 4
    set_up_apim
    azure.first_logged_call = Time.utc(2025, 3, 12)
    azure.add_account("clinic", email: "it@clinic.example")
    azure.add_account("council", email: "it@council.example")
    sync
  end

  def years(sid)
    described_class
      .new(DiscourseApim::Key.all)
      .for(key(sid))
      .map { |year| [year.name, year.calls, year.months] }
  end

  it "adds up successful calls by month, from the first one that had any" do
    add_usage(key("free-clinic"), Time.utc(2025, 12, 31), hourly: false, other: 5)
    add_usage(key("free-clinic"), Time.utc(2026, 2, 3), hourly: false, success: 10, other: 5)
    add_usage(key("free-clinic"), Time.utc(2026, 4, 1), hourly: false, success: 20)
    add_usage(key("free-clinic"), Time.utc(2026, 4, 30), hourly: false, success: 30)
    add_usage(key("free-clinic"), Time.utc(2026, 12, 24), hourly: false, success: 40)
    add_usage(key("free-clinic"), Time.utc(2026, 12, 24, 9), hourly: true, success: 40)
    add_usage(key("free-council"), Time.utc(2026, 12, 24), hourly: false, success: 7)

    expect(years("free-clinic")).to eq(
      [
        ["2026/27 so far", 90, [50, *[0] * 7, 40, nil, nil, nil]],
        ["2025/26", 10, [*[nil] * 10, 10, 0]],
      ],
    )
    expect(years("free-council")).to eq([["2026/27 so far", 7, [*[nil] * 8, 7, nil, nil, nil]]])
  end

  it "has nothing for a key that hasn't been used" do
    expect(years("free-clinic")).to eq([])
  end
end
