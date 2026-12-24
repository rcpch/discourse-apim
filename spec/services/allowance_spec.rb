# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::Allowance do
  let(:now) { Time.utc(2026, 12, 22, 14, 30) }
  let(:plan) do
    DiscourseApim::Plan.create!(
      azure_id: "p",
      name: "P",
      quota_calls: 250,
      quota_seconds: 30.days.to_i,
    )
  end
  let(:apim_key) do
    DiscourseApim::Key.create!(
      azure_id: "k",
      state: "active",
      plan_azure_id: plan.azure_id,
      azure_created_at: Time.utc(2026, 10, 1, 9),
    )
  end
  let(:allowance) { described_class.for([apim_key], now: now)[apim_key.id] }

  it "counts from when the key was created, like Azure" do
    expect(allowance.starts_at).to eq_time(Time.utc(2026, 11, 30, 9))
    expect(allowance.ends_at).to eq_time(Time.utc(2026, 12, 30, 9))
  end

  it "only counts this period's successful calls, like Azure" do
    add_usage(apim_key, Time.utc(2026, 11, 30, 8), hourly: true, success: 100)
    add_usage(apim_key, Time.utc(2026, 11, 30, 9), hourly: true, success: 10, other: 2)
    add_usage(apim_key, Time.utc(2026, 12, 20, 9), hourly: true, success: 5, blocked: 50, failed: 3)

    expect(allowance).to have_attributes(used: 15, remaining: 235, enforced: true)
  end

  it "counts from the nearest hour when the key wasn't created on one" do
    [[20, 9], [40, 10]].each do |minute, hour|
      apim_key.update!(azure_created_at: Time.utc(2026, 10, 1, 9, minute))
      DiscourseApim::Usage.delete_all
      (8..10).each { |h| add_usage(apim_key, Time.utc(2026, 11, 30, h), hourly: true, success: 1) }

      used = described_class.for([apim_key], now: now)[apim_key.id].used
      expect(used).to eq(11 - hour)
    end
  end

  it "keeps track of limits that reset every day" do
    plan.update!(quota_seconds: 1.day.to_i)
    add_usage(apim_key, Time.utc(2026, 12, 22, 8), hourly: true, success: 100)
    add_usage(apim_key, Time.utc(2026, 12, 22, 9), hourly: true, success: 240)
    add_usage(apim_key, Time.utc(2026, 12, 21), hourly: false, success: 240)

    expect(allowance).to have_attributes(
      used: 240,
      ends_at: eq_time(Time.utc(2026, 12, 23, 9)),
      near_limit?: false,
      runs_out_at: nil,
    )
  end

  it "doesn't guess at limits that reset within a day, or never" do
    [0, 1.hour.to_i].each do |seconds|
      plan.update!(quota_seconds: seconds)
      expect(described_class.for([apim_key.reload], now: now)).to be_empty
    end

    plan.update!(guide_calls_per_month: 2000)
    expect(described_class.for([apim_key.reload], now: now)[apim_key.id]).to have_attributes(
      limit: 2000,
      enforced: false,
    )
  end

  it "works out when it'll run out, if that's before it resets" do
    add_usage(apim_key, Time.utc(2026, 12, 21, 9), hourly: true, success: 150)
    add_usage(apim_key, Time.utc(2026, 12, 21), hourly: false, success: 140)
    expect(allowance.runs_out_at).to eq_time(now + 5.days)

    DiscourseApim::Usage.daily.update_all(success: 14)
    expect(described_class.for([apim_key], now: now)[apim_key.id].runs_out_at).to be_nil
  end

  it "uses calendar months for a guide limit" do
    plan.update!(quota_calls: nil, quota_seconds: nil, guide_calls_per_month: 2000)
    add_usage(apim_key, Time.utc(2026, 11, 30), hourly: false, success: 100)
    add_usage(apim_key, Time.utc(2026, 12, 1), hourly: false, success: 7)

    expect(allowance).to have_attributes(
      limit: 2000,
      used: 7,
      enforced: false,
      ends_at: eq_time(Time.utc(2027, 1, 1)),
    )
  end

  it "uses the customer's own guide first, even without a plan" do
    plan.update!(quota_calls: nil, quota_seconds: nil, guide_calls_per_month: 2000)
    apim_key.update!(guide_calls_per_month: 5000)
    expect(allowance.limit).to eq(5000)

    apim_key.update!(plan_azure_id: nil)
    expect(described_class.for([apim_key.reload], now: now)[apim_key.id]).to have_attributes(
      limit: 5000,
      enforced: false,
    )
  end

  it "shows the limit Azure enforces rather than a guide" do
    apim_key.update!(guide_calls_per_month: 5000)
    expect(allowance).to have_attributes(limit: 250, enforced: true)
  end

  describe "when the key was moved to this plan part of the way through" do
    before do
      apim_key.update!(plan_changed_at: Time.utc(2026, 12, 20, 9))
      add_usage(apim_key, Time.utc(2026, 12, 20, 8), hourly: true, success: 100)
      add_usage(apim_key, Time.utc(2026, 12, 20, 9), hourly: true, success: 10)
      add_usage(apim_key, Time.utc(2026, 12, 20), hourly: false, success: 110)
    end

    it "only counts calls since then towards a limit, which resets when it would have" do
      expect(allowance).to have_attributes(
        used: 10,
        counts_from: eq_time(Time.utc(2026, 12, 20, 9)),
        starts_at: eq_time(Time.utc(2026, 11, 30, 9)),
        ends_at: eq_time(Time.utc(2026, 12, 30, 9)),
      )
    end

    it "only counts calls since then towards a guide" do
      plan.update!(quota_calls: nil, quota_seconds: nil, guide_calls_per_month: 2000)
      expect(allowance).to have_attributes(used: 10, enforced: false)
    end

    it "counts everything once that period is over" do
      add_usage(apim_key, Time.utc(2027, 1, 2, 9), hourly: true, success: 30)

      later = described_class.for([apim_key], now: Time.utc(2027, 1, 3))[apim_key.id]
      expect(later).to have_attributes(used: 30, counts_from: later.starts_at)
    end
  end

  it "is nothing for a key without a limit" do
    plan.update!(quota_calls: nil)
    expect(allowance).to be_nil
  end
end
