# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::AlertCheck do
  # A Tuesday
  let(:now) { Time.utc(2026, 12, 22, 14, 5) }
  let(:plan) do
    DiscourseApim::Plan.create!(
      azure_id: "p",
      name: "P",
      quota_calls: 100,
      quota_seconds: 30.days.to_i,
    )
  end

  before { PluginStore.set("discourse-apim", "known_from", (now - 40.days).iso8601) }

  def make_key(id, plan: nil)
    DiscourseApim::Key.create!(
      azure_id: id,
      state: "active",
      plan_azure_id: plan&.azure_id,
      azure_created_at: now - 2.days,
    )
  end

  def check(at = now)
    described_class.new(now: at).run.map { |alert| [alert.key.azure_id, alert.kind] }
  end

  # 10 calls an hour, 8am to 6pm on weekdays, until the given time
  def office_hours(key, until_time, from: now - 36.days)
    rows = []
    time = from.beginning_of_hour
    while time < until_time
      if time.on_weekday? && time.hour.between?(8, 17)
        rows << { key_id: key.id, hourly: true, starts_at: time, success: 10 }
      end
      time += 1.hour
    end
    DiscourseApim::Usage.insert_all!(rows)
  end

  describe "limits" do
    let(:apim_key) { make_key("k", plan: plan) }

    def use(calls, at: now)
      DiscourseApim::Usage.where(key: apim_key).delete_all
      add_usage(apim_key, at.beginning_of_hour, hourly: true, success: calls)
    end

    it "warns once at each level" do
      use(74)
      expect(check).to be_empty
      use(75)
      expect(check).to eq([%w[k limit_75]])
      expect(check).to be_empty
      use(95)
      expect(check).to eq([%w[k limit_90]])
      use(100)
      expect(check).to eq([%w[k limit_100]])
      expect(check).to be_empty
      expect(DiscourseApim::Alert.open.pluck(:kind)).to eq(["limit_100"])
    end

    it "sends one alert when several levels are passed together" do
      use(120)
      expect(check).to eq([%w[k limit_100]])
      expect(check).to be_empty
    end

    it "warns once about a guide limit, when it's passed, as nothing gets blocked" do
      plan.update!(quota_calls: nil, quota_seconds: nil, guide_calls_per_month: 100)
      add_usage(apim_key, now.beginning_of_day, hourly: false, success: 95)
      expect(check).to be_empty

      DiscourseApim::Usage.update_all(success: 130)
      expect(check).to eq([%w[k limit_100]])
      expect(DiscourseApim::Alert.sole.details["enforced"]).to eq(false)
      expect(check).to be_empty

      PluginStore.set("discourse-apim", "last_synced_at", now.iso8601)
      stats = DiscourseApim::Health.for([apim_key.reload], now: now)[apim_key.id]
      expect(stats.status).to eq("over_guide")
      expect(DiscourseApim::Health::NEEDS_ATTENTION).not_to include("over_guide")
    end

    it "mentions a daily limit at most once a week, and only when it's been reached" do
      plan.update!(quota_seconds: 1.day.to_i)
      use(95)
      expect(check).to be_empty

      days_with_alerts =
        [0, 1, 6, 8].select do |days|
          time = now + days.days
          freeze_time(time)
          use(100, at: time)
          check(time).any?
        end
      expect(days_with_alerts).to eq([0, 8])
    end

    it "starts again in the next period" do
      use(120)
      check
      expect(check(now + 30.days)).to be_empty
      expect(DiscourseApim::Alert.open).to be_empty

      add_usage(apim_key, (now + 30.days).beginning_of_hour, hourly: true, success: 80)
      expect(check(now + 30.days)).to eq([%w[k limit_75]])
    end

    it "starts again on another plan" do
      use(100, at: now - 3.hours)
      expect(check).to eq([%w[k limit_100]])

      apim_key.update!(plan_changed_at: now - 1.hour)
      expect(check).to be_empty
      expect(DiscourseApim::Alert.open).to be_empty

      add_usage(apim_key, now.beginning_of_hour, hourly: true, success: 100)
      expect(check).to eq([%w[k limit_100]])
    end
  end

  it "keeps warning about a key that's been posted until it's replaced" do
    freeze_time now
    apim_key = make_key("k")
    apim_key.update!(fingerprints: %w[posted spare])
    DiscourseApim::Alert.raise_once(apim_key, "leaked", "today", "fingerprint" => "posted")

    check(now + 3.weeks)
    apim_key.update!(state: "suspended")
    check(now + 4.weeks)
    expect(DiscourseApim::Alert.open.pluck(:kind)).to eq(%w[leaked])

    apim_key.update!(fingerprints: %w[spare new])
    check(now + 5.weeks)
    expect(DiscourseApim::Alert.open).to be_empty
  end

  describe "errors" do
    let(:apim_key) { make_key("k") }
    let(:this_hour) { now.beginning_of_hour }

    def mostly_rejected(key, time)
      add_usage(key, time, hourly: true, success: 20, other: 80)
    end

    it "warns when most calls are rejected, then resolves" do
      mostly_rejected(apim_key, this_hour)
      expect(check).to eq([%w[k errors]])
      expect(DiscourseApim::Alert.sole.details).to include("calls" => 100, "percent" => 80)
      expect(check).to be_empty

      add_usage(apim_key, this_hour + 7.hours, hourly: true, success: 100)
      expect(check(now + 7.hours)).to be_empty
      expect(DiscourseApim::Alert.open).to be_empty
    end

    it "says so if it's the API that's failing, unless your team would rather not" do
      DiscourseApim::Api.create!(azure_id: "growth", name: "Growth API")
      DiscourseApim::ApiUsage.create!(
        api_azure_id: "growth",
        date: now.to_date,
        calls: 400,
        failed: 100,
        keys_used: 4,
        keys_failed: 2,
        average_ms: 40,
      )
      keys = %w[a b c].map { |id| make_key(id) }
      keys.each { |key| mostly_rejected(key, this_hour) }
      freeze_time now
      add_errors("a", 0, 80)
      add_errors("b", 0, 80, code: 400)

      expect(check).to contain_exactly(%w[a errors], %w[b errors], %w[c errors])
      expect(DiscourseApim::Alert.all.to_h { |alert| [alert.key.azure_id, alert.wording] }).to eq(
        "a" => "errors_api",
        "b" => "errors",
        "c" => "errors",
      )
      expect(DiscourseApim::Alert.first.details).to include("api" => "Growth API")

      DiscourseApim::Alert.delete_all
      SiteSetting.discourse_apim_show_api_problems = false
      check
      expect(DiscourseApim::Alert.all.map(&:wording).uniq).to eq(["errors"])
    end

    it "ignores small numbers, and less than half" do
      add_usage(apim_key, this_hour, hourly: true, success: 1, other: 10)
      add_usage(make_key("k2"), this_hour, hourly: true, success: 60, other: 40)
      expect(check).to be_empty
    end

    it "ignores keys that are often like this" do
      mostly_rejected(apim_key, this_hour - 3.days)
      mostly_rejected(apim_key, this_hour)
      expect(check).to be_empty
    end

    it "leaves calls blocked by a limit to the limit alert" do
      limited = make_key("limited", plan: plan)
      add_usage(limited, this_hour, hourly: true, success: 100, blocked: 200)
      expect(check).to eq([%w[limited limit_100]])
    end

    it "doesn't tell customers to check their systems when it's happening to most of them" do
      keys = 5.times.map { |i| make_key("k#{i}") }
      keys.each { |key| mostly_rejected(key, this_hour) }
      expect(check).to be_empty
      expect(described_class.widespread(now: now)).to eq("errors")
    end
  end

  describe "going quiet" do
    it "notices a key stopping, once, until it comes back" do
      apim_key = make_key("k")
      office_hours(apim_key, Time.utc(2026, 12, 22, 10))

      expect(check(Time.utc(2026, 12, 22, 14, 5))).to be_empty
      expect(check(Time.utc(2026, 12, 22, 15, 5))).to eq([%w[k quiet]])
      expect(DiscourseApim::Alert.sole.details).to include("usual_calls" => 50)
      expect(check(Time.utc(2026, 12, 22, 17, 5))).to be_empty

      add_usage(apim_key, Time.utc(2026, 12, 22, 18), hourly: true, success: 1)
      check(Time.utc(2026, 12, 22, 19, 5))
      expect(DiscourseApim::Alert.open).to be_empty
    end

    it "isn't fooled by nights and weekends" do
      office_hours(make_key("k"), Time.utc(2026, 12, 18, 18))

      expect(check(Time.utc(2026, 12, 19, 3, 5))).to be_empty
      expect(check(Time.utc(2026, 12, 20, 14, 5))).to be_empty
      expect(check(Time.utc(2026, 12, 21, 12, 5))).to be_empty
      expect(check(Time.utc(2026, 12, 21, 13, 5))).to eq([%w[k quiet]])
    end

    it "waits longer for keys that have been quiet before" do
      apim_key = make_key("k")
      office_hours(apim_key, Time.utc(2026, 12, 21, 18))
      # Didn't start until 2pm on one day last week
      DiscourseApim::Usage.where(
        starts_at: Time.utc(2026, 12, 15)...Time.utc(2026, 12, 15, 14),
      ).delete_all

      expect(check(Time.utc(2026, 12, 22, 17, 5))).to be_empty
      expect(check(Time.utc(2026, 12, 22, 18, 5))).to eq([%w[k quiet]])
    end

    it "says nothing about keys that are only used now and then" do
      apim_key = make_key("k")
      [1, 9, 17, 25].each do |days|
        add_usage(apim_key, (now - days.days).beginning_of_hour, hourly: true, success: 500)
      end
      expect(check).to be_empty
    end

    it "says nothing when most keys are quiet together, such as on a holiday" do
      keys = 5.times.map { |i| make_key("k#{i}") }
      keys.each { |k| office_hours(k, Time.utc(2026, 12, 21, 18)) }
      expect(check).to be_empty
      expect(described_class.widespread(now: now)).to eq("quiet")
    end

    it "says so when nobody at all has called for days, as the logs may have stopped" do
      PluginStore.set("discourse-apim", "last_synced_at", now.iso8601)
      add_usage(make_key("k"), (now - 3.days).beginning_of_day, hourly: false, success: 1)
      expect(described_class.widespread(now: now)).to eq("silent")

      add_usage(make_key("k2"), now.beginning_of_day, hourly: false, success: 1)
      expect(described_class.widespread(now: now)).to be_nil
    end

    it "doesn't hold a holiday against anyone who's a bit late back" do
      late, *others = 5.times.map { |i| make_key("k#{i}") }
      [late, *others].each { |k| office_hours(k, Time.utc(2026, 12, 21, 18)) }
      expect(check(Time.utc(2026, 12, 23, 0, 5))).to be_empty # all away on the 22nd

      others.each { |k| office_hours(k, Time.utc(2026, 12, 23, 12), from: Time.utc(2026, 12, 23)) }
      expect(check(Time.utc(2026, 12, 23, 12, 5))).to be_empty

      others.each do |k|
        office_hours(k, Time.utc(2026, 12, 23, 13), from: Time.utc(2026, 12, 23, 12))
      end
      expect(check(Time.utc(2026, 12, 23, 13, 5))).to eq([%w[k0 quiet]])
    end

    it "still notices one of many" do
      keys = 5.times.map { |i| make_key("k#{i}") }
      keys.each_with_index { |k, i| office_hours(k, Time.utc(2026, 12, i.zero? ? 21 : 22, 14)) }
      expect(check).to eq([%w[k0 quiet]])
    end

    it "waits until there's enough history to compare with" do
      office_hours(make_key("k"), Time.utc(2026, 12, 21, 18))
      PluginStore.set("discourse-apim", "known_from", (now - 20.days).iso8601)
      expect(check).to be_empty
    end
  end
end
