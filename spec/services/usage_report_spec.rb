# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::UsageReport do
  let(:azure) { FakeAzure.new }

  fab!(:admin) { Fabricate(:admin, email: "sam@team.example") }

  before do
    freeze_time Time.utc(2026, 12, 24, 14, 30)
    SiteSetting.discourse_apim_year_start_month = 4
    set_up_apim
    azure.first_logged_call = Time.utc(2025, 3, 12)
    azure.add_account("clinic", email: "it@clinic.example")
    azure.add_account("council", email: "it@council.example", product: "paid")
    sync
    DiscourseApim::Plan.find_by!(azure_id: "paid").update!(guide_calls_per_month: 2000)
  end

  def calls_on(sid, date, calls)
    add_usage(key(sid), date.beginning_of_day, hourly: false, success: calls, other: 3)
  end

  def report(period)
    described_class.new(admin.guardian, DiscourseApim::UsagePeriod.find(period))
  end

  def organisation(name, period)
    report(period).organisations.find { |line| line.name == name }
  end

  describe "#organisations" do
    it "adds up each one's successful calls, with the most first" do
      azure.add_account("ward", email: "ward@council.example", product: "paid")
      sync
      calls_on("free-clinic", Date.new(2026, 4, 1), 100)
      calls_on("paid-council", Date.new(2026, 11, 30), 50)
      calls_on("paid-council", Date.new(2026, 12, 24), 60)
      calls_on("paid-ward", Date.new(2026, 12, 1), 70)
      calls_on("paid-ward", Date.new(2026, 3, 31), 1000)

      council, clinic = report("2026").organisations
      expect(council).to have_attributes(
        name: "council.example",
        contact: "it@council.example",
        calls: 180,
        months: [*[0] * 7, 50, 130, nil, nil, nil],
      )
      expect(council.keys.map { |key| key.values_at(:reference, :title) }).to eq(
        [%w[paid-council it@council.example], %w[paid-ward ward@council.example]],
      )
      expect(clinic).to have_attributes(calls: 100, months: [100, *[0] * 8, nil, nil, nil])

      expect(organisation("council.example", "2026-12")).to have_attributes(
        calls: 130,
        months: [130],
      )
      expect(report("2026-12").organisations.map(&:name)).to eq(["council.example"])
    end

    it "compares them with the same time a year before" do
      calls_on("free-clinic", Date.new(2025, 12, 24), 40)
      calls_on("free-clinic", Date.new(2025, 12, 25), 500)
      calls_on("free-clinic", Date.new(2026, 12, 2), 10)

      expect(organisation("clinic.example", "2026-12")).to have_attributes(
        calls: 10,
        previous_calls: 40,
      )
      expect(organisation("clinic.example", "2025")).to have_attributes(
        calls: 540,
        previous_calls: nil,
      )
    end

    it "waits for a week before comparing them" do
      calls_on("free-clinic", Date.new(2026, 11, 2), 10)

      freeze_time Time.utc(2026, 11, 6, 10)
      expect(organisation("clinic.example", "2026-11")).to have_attributes(previous_calls: nil)

      freeze_time Time.utc(2026, 11, 7, 10)
      expect(organisation("clinic.example", "2026-11")).to have_attributes(previous_calls: 0)
    end

    it "says who's new, and who's stopped" do
      calls_on("free-clinic", Date.new(2025, 3, 20), 10)
      calls_on("free-clinic", Date.new(2026, 9, 25), 10)
      calls_on("paid-council", Date.new(2026, 5, 6), 10)
      calls_on("paid-council", Date.new(2026, 9, 24), 10)

      expect(organisation("clinic.example", "2026")).to have_attributes(
        started_on: nil,
        stopped_on: nil,
      )
      expect(organisation("council.example", "2026")).to have_attributes(
        started_on: Date.new(2026, 5, 6),
        stopped_on: Date.new(2026, 9, 24),
      )
      expect(organisation("council.example", "2026-05")).to have_attributes(
        started_on: Date.new(2026, 5, 6),
        stopped_on: nil,
      )
    end

    it "adds up calls above a guide by month" do
      calls_on("paid-council", Date.new(2026, 5, 6), 2100)
      calls_on("paid-council", Date.new(2026, 6, 6), 1900)
      calls_on("paid-council", Date.new(2026, 7, 6), 2300)
      # Azure blocks any over this one
      calls_on("free-clinic", Date.new(2026, 7, 6), 260)

      expect(organisation("council.example", "2026")).to have_attributes(above_guide: 400)
      expect(organisation("council.example", "2026-07")).to have_attributes(above_guide: 300)
      expect(organisation("clinic.example", "2026-07")).to have_attributes(above_guide: 0)
    end

    it "doesn't hold calls made on another plan against a guide" do
      calls_on("paid-council", Date.new(2026, 5, 6), 2100)
      calls_on("paid-council", Date.new(2026, 5, 7), 2300)
      key("paid-council").update!(plan_changed_at: Time.utc(2026, 5, 6, 14))

      expect(organisation("council.example", "2026-05")).to have_attributes(
        calls: 4400,
        above_guide: 300,
      )
    end

    it "includes keys that no longer work, but not your own" do
      calls_on("free-clinic", Date.new(2026, 5, 6), 10)
      calls_on("paid-council", Date.new(2026, 5, 6), 20)
      key("free-clinic").update!(state: "cancelled")
      key("paid-council").update!(arrangement: "ours")

      expect(report("2026").organisations.sole).to have_attributes(
        name: "clinic.example",
        agreed: "free",
      )
    end

    it "waits for Azure's figures" do
      calls_on("free-clinic", Date.new(2026, 5, 6), 10)
      PluginStore.remove("discourse-apim", "last_synced_at")

      expect(report("2026")).to have_attributes(ready: false, organisations: [])
    end
  end

  describe "#totals" do
    it "adds everyone up, including anyone who only made calls a year before" do
      azure.add_account("app", email: "dev@app.example")
      sync
      calls_on("free-clinic", Date.new(2025, 12, 2), 40)
      calls_on("free-clinic", Date.new(2026, 12, 2), 10)
      calls_on("paid-council", Date.new(2025, 12, 1), 80)
      calls_on("free-app", Date.new(2026, 12, 1), 25)
      key("free-app").update!(arrangement: "ours")

      expect(report("2026-12").totals).to include(
        calls: 10,
        previous_calls: 120,
        organisations: 1,
        previous_organisations: 2,
        own_calls: 25,
      )
      expect(report("2025").totals).to include(
        calls: 120,
        previous_calls: nil,
        previous_organisations: nil,
      )
    end
  end

  describe "#monthly_totals" do
    it "has the same for each month so far" do
      calls_on("free-clinic", Date.new(2025, 9, 1), 5)
      calls_on("free-clinic", Date.new(2026, 4, 6), 10)
      calls_on("paid-council", Date.new(2026, 4, 7), 20)
      calls_on("paid-council", Date.new(2026, 12, 7), 30)

      months = report("2026").monthly_totals
      expect(months.pluck(:id)).to eq(%w[04 05 06 07 08 09 10 11 12].map { |id| "2026-#{id}" })
      expect(months.first).to eq(
        id: "2026-04",
        name: "April 2026",
        calls: 30,
        organisations: 2,
        started: 1,
        stopped: 1,
      )
      expect(months.last).to include(
        name: "December 2026 so far",
        calls: 30,
        organisations: 1,
        started: 0,
      )
    end
  end

  describe "what isn't known" do
    it "includes who's new if the figures start less than three months before" do
      calls_on("free-clinic", Date.new(2025, 3, 20), 10)
      calls_on("paid-council", Date.new(2025, 6, 20), 10)

      expect(report("2024")).to have_attributes(known_from: Date.new(2025, 3, 12))
      expect(report("2024").totals).to include(started: nil, stopped: 1)
      expect(organisation("clinic.example", "2024")).to have_attributes(
        months: [*[nil] * 11, 10],
        started_on: nil,
        stopped_on: Date.new(2025, 3, 20),
      )

      expect(report("2025")).to have_attributes(known_from: nil)
      expect(report("2025").totals).to include(started: nil)
      expect(organisation("council.example", "2025")).to have_attributes(
        started_on: Date.new(2025, 6, 20),
      )
      expect(report("2025").monthly_totals.pluck(:started)).to eq([nil, nil, nil, *[0] * 9])
      expect(report("2025-07").totals).to include(started: 0)
    end

    it "includes who's stopped until it's been three months" do
      calls_on("free-clinic", Date.new(2026, 11, 2), 10)

      expect(report("2026-11").totals).to include(started: 1, stopped: nil)
      expect(organisation("clinic.example", "2026-11")).to have_attributes(stopped_on: nil)
      expect(report("2026").monthly_totals.pluck(:stopped)).to eq([*[0] * 6, nil, nil, nil])
    end
  end

  describe "#csv_rows" do
    before do
      calls_on("paid-council", Date.new(2025, 4, 6), 100)
      calls_on("paid-council", Date.new(2026, 4, 6), 2500)
      calls_on("paid-council", Date.new(2026, 11, 6), 700)
      calls_on("free-clinic", Date.new(2025, 11, 6), 10)
      key("paid-council").update!(organisation: "Eastvale Council", arrangement: "paying")
    end

    def spreadsheet(period)
      header, *rows = report(period).csv_rows
      rows.map { |row| header.zip(row).to_h }
    end

    it "has a column for each month of a year" do
      expect(spreadsheet("2026").sole).to eq(
        "Organisation" => "Eastvale Council",
        "Contact email" => "it@council.example",
        "Agreed" => "Paying",
        "Plan or API" => "Paid",
        "April 2026" => 2500,
        "May 2026" => 0,
        "June 2026" => 0,
        "July 2026" => 0,
        "August 2026" => 0,
        "September 2026" => 0,
        "October 2026" => 0,
        "November 2026" => 700,
        "December 2026 so far" => 0,
        "Successful calls" => 3200,
        "Successful calls, same time the year before" => 100,
        "Calls above their guide" => 500,
        "First call, if they're new" => nil,
        "Last call, if they've stopped" => nil,
      )
    end

    it "has one column for a month" do
      expect(spreadsheet("2026-11").sole).to include(
        "Organisation" => "Eastvale Council",
        "November 2026" => 700,
        "Calls above their guide" => 0,
      )
      expect(spreadsheet("2026-11").sole).not_to include("Successful calls")
    end
  end
end
