# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::Sync do
  let(:azure) { FakeAzure.new }
  let(:sid) { "free-customer" }

  before do
    freeze_time Time.utc(2026, 12, 22, 14, 30)
    set_up_apim
    azure.add_account("customer", email: "customer@example.org", created: "2026-12-01T09:00:00Z")
  end

  def usage(hourly:)
    key(sid).usages.where(hourly: hourly).order(:starts_at).pluck(:starts_at, :success).to_h
  end

  it "copies plans, limits and APIs" do
    sync

    expect(DiscourseApim::Plan.find_by(azure_id: "free")).to have_attributes(
      name: "Free",
      self_service: true,
      published: true,
      quota_calls: 250,
      quota_seconds: 2_592_000,
      api_ids: ["growth"],
    )
    expect(DiscourseApim::Api.sole).to have_attributes(
      base_url: "https://example.azure-api.net/growth/v1",
      key_header: "Subscription-Key",
    )
  end

  it "uses your own domain if you have one" do
    SiteSetting.discourse_apim_gateway_url = "https://api.example.com/"
    sync

    expect(DiscourseApim::Api.sole.base_url).to eq("https://api.example.com/growth/v1")
  end

  it "ignores limits it can't read" do
    expect(described_class.policy_limits(nil)).to eq({})
    expect(
      described_class.policy_limits(
        "<policies><inbound><quota-by-key calls='5' /></inbound></policies>",
      )[
        :quota_calls
      ],
    ).to be_nil
    expect(
      described_class.policy_limits(
        "<policies><inbound><rate-limit calls='5' renewal-period='60' /></inbound></policies>",
      ),
    ).to include(rate_calls: 5, rate_seconds: 60)
  end

  it "updates the latest figures without counting twice" do
    azure.record(sid, Time.utc(2026, 12, 22, 14, 5), success: 3)
    2.times { sync }
    azure.record(sid, Time.utc(2026, 12, 22, 14, 20), success: 4)
    sync

    expect(usage(hourly: true)).to eq(Time.utc(2026, 12, 22, 14) => 7)
    expect(usage(hourly: false)).to eq(Time.utc(2026, 12, 22) => 7)
    expect(key(sid).last_called_at).to eq_time(Time.now)
  end

  it "only moves the last call on when there's been another" do
    azure.record(sid, Time.utc(2026, 12, 22, 14, 5), success: 3)
    sync
    freeze_time Time.utc(2026, 12, 22, 14, 50)
    sync
    expect(key(sid).last_called_at).to eq_time(Time.utc(2026, 12, 22, 14, 30))

    freeze_time Time.utc(2026, 12, 22, 15, 10)
    azure.record(sid, Time.utc(2026, 12, 22, 14, 58), success: 1)
    sync
    expect(key(sid).last_called_at).to eq_time(Time.utc(2026, 12, 22, 15))
  end

  it "fills the gap after an outage" do
    sync
    azure.record(sid, Time.utc(2026, 12, 22, 20, 5), success: 1)
    azure.record(sid, Time.utc(2026, 12, 23, 9, 5), success: 2)

    freeze_time Time.utc(2026, 12, 24, 8)
    sync

    expect(usage(hourly: true).values).to eq([1, 2])
    expect(usage(hourly: false).values).to eq([1, 2])
  end

  it "catches up after a long outage, even if Azure asks us to slow down" do
    sync
    azure.record(sid, Time.utc(2026, 12, 23, 9, 5), success: 1)
    azure.record(sid, Time.utc(2027, 1, 9, 9, 5), success: 2)
    freeze_time Time.utc(2027, 1, 10, 8)

    fetch = azure.method(:usage_by_subscription_between)
    rounds = 0
    while (described_class.last_synced_at || 1.year.ago) < Time.now && rounds < 10
      allowed = 110
      azure.define_singleton_method(:usage_by_subscription_between) do |from:, to:|
        raise AzureAPIMError.new("Too many requests", status: 429) if (allowed -= 1).negative?
        fetch.call(from: from, to: to)
      end
      described_class.run
      rounds += 1
    end

    expect(rounds).to be_between(2, 9)
    expect(usage(hourly: false).values).to eq([1, 2])
    expect(usage(hourly: true)).to include(Time.utc(2027, 1, 9, 9) => 2)
  end

  it "fetches history back to the first key, a bit at a time" do
    azure.subscriptions.values.sole["properties"]["createdDate"] = "2026-06-01T09:00:00Z"
    azure.record(sid, Time.utc(2026, 6, 1, 9, 30), success: 8)
    azure.record(sid, Time.utc(2026, 12, 1, 9, 30), success: 5)
    sync

    stub_const(described_class, "BACKFILL_WINDOWS", 100) do
      # The last two months of days come first
      expect(described_class.new.backfill).to eq(true)
      expect(usage(hourly: false)).to eq(Time.utc(2026, 12, 1) => 5)
      expect(described_class.history_ready?).to eq(false)

      rounds = 1
      rounds += 1 while described_class.new.backfill && rounds < 50
      # 204 days and 960 hours is 11 full rounds and a bit
      expect(rounds).to eq(11)
    end

    expect(usage(hourly: false)).to eq(Time.utc(2026, 6, 1) => 8, Time.utc(2026, 12, 1) => 5)
    expect(usage(hourly: true)).to eq(Time.utc(2026, 12, 1, 9) => 5)
    expect(described_class.daily_from).to eq_time(Time.utc(2026, 6, 1))
    expect(described_class.history_ready?).to eq(true)
  end

  it "is ready straight away when there's no history to fetch" do
    azure.subscriptions.values.sole["properties"]["createdDate"] = Time.now.utc.iso8601
    sync

    expect(described_class.new.backfill).to eq(false)
    expect(described_class.ready?).to eq(true)
  end

  it "forgets keys that are deleted from Azure" do
    azure.add_account("other", email: "other@example.org")
    azure.record(sid, Time.now, success: 1)
    sync
    azure.subscriptions.delete(sid)
    sync

    expect(DiscourseApim::Key.pluck(:azure_id)).to eq(["free-other"])
    expect(DiscourseApim::Usage.count).to eq(0)
  end

  it "leaves out the built-in key that opens every API" do
    azure.subscriptions["master"] = {
      "name" => "master",
      "properties" => {
        "displayName" => "Built-in all-access subscription",
        "scope" => "/",
        "state" => "active",
      },
    }
    sync

    expect(DiscourseApim::Key.pluck(:azure_id)).to eq([sid])
  end

  it "doesn't believe that every key has gone" do
    sync
    azure.subscriptions.clear

    expect(described_class.run).to be_nil
    expect(DiscourseApim::Key.count).to eq(1)
  end

  it "picks up where it left off when Azure asks us to slow down" do
    azure.record(sid, Time.utc(2026, 12, 2, 9, 30), success: 5)
    sync
    azure.stubs(:usage_by_subscription_between).raises(
      AzureAPIMError.new("Too many requests", status: 429),
    )
    expect(described_class.new.backfill).to eq(true)
    expect(described_class.last_error).to be_nil

    azure.unstub(:usage_by_subscription_between)
    expect(described_class.new.backfill).to eq(true)
    expect(described_class.new.backfill).to eq(false)
    expect(usage(hourly: false)).to eq(Time.utc(2026, 12, 2) => 5)
  end

  it "keeps what it has when Azure fails, and says so" do
    sync
    azure.stubs(:list_subscriptions).raises(AzureAPIMError.new("Forbidden", "AuthorizationFailed"))

    expect(described_class.run).to be_nil
    expect(described_class.last_error).to eq("Forbidden")
    expect(DiscourseApim::Key.count).to eq(1)

    azure.unstub(:list_subscriptions)
    described_class.run
    expect(described_class.last_error).to be_nil
  end
end
