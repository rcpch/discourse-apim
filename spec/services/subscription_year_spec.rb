# frozen_string_literal: true

require_relative "../../services/subscription_year"

RSpec.describe SubscriptionYear do
  def period(created, now)
    SubscriptionYear.current_period(created_at: Time.utc(*created), now: Time.utc(*now))
  end

  it "starts at creation during the first year" do
    expect(period([2026, 3, 15, 10], [2026, 12, 7])).to eq(
      [Time.utc(2026, 3, 15, 10), Time.utc(2027, 3, 15, 10)],
    )
  end

  it "resets on the anniversary of creation, not 1st January" do
    expect(period([2024, 3, 15, 10], [2026, 12, 7])).to eq(
      [Time.utc(2026, 3, 15, 10), Time.utc(2027, 3, 15, 10)],
    )
  end

  it "uses the previous anniversary when this year's hasn't happened yet" do
    expect(period([2024, 3, 15, 10], [2026, 3, 15, 9])).to eq(
      [Time.utc(2025, 3, 15, 10), Time.utc(2026, 3, 15, 10)],
    )
  end

  it "handles subscriptions created on 29th February" do
    expect(period([2024, 2, 29], [2027, 6, 1])).to eq(
      [Time.utc(2027, 2, 28), Time.utc(2028, 2, 29)],
    )
  end

  it "doesn't start before the subscription was created" do
    expect(period([2026, 12, 8], [2026, 12, 7])).to eq(
      [Time.utc(2026, 12, 8), Time.utc(2027, 12, 8)],
    )
  end
end
