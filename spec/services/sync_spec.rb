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
      description: "<p>For <strong>small</strong> use</p>",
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

  it "notes when a key was moved to another plan" do
    sync
    expect(key(sid).plan_changed_at).to be_nil

    azure.move_subscription(sid:, product: "paid")
    sync
    expect(key(sid).plan_changed_at).to eq_time(Time.utc(2026, 12, 22, 14, 30))

    freeze_time 10.minutes.from_now
    sync
    expect(key(sid).plan_changed_at).to eq_time(Time.utc(2026, 12, 22, 14, 30))
  end

  it "remembers the time a key was created, as that's when its limit resets" do
    sync

    expect(key(sid).azure_created_at).to eq_time(Time.utc(2026, 12, 1, 9))
  end

  it "uses your own domain if you have one" do
    SiteSetting.discourse_apim_gateway_url = "https://api.example.com/"
    sync

    expect(DiscourseApim::Api.sole.base_url).to eq("https://api.example.com/growth/v1")
  end

  it "says where an API's version goes, however it's done" do
    {
      "a" => ["Segment", {}],
      "b" => ["Query", { "versionQueryName" => "api-version" }],
      "c" => ["Header", { "versionHeaderName" => "Api-Version" }],
    }.each do |name, (scheme, details)|
      azure.add_api(
        name,
        path: name,
        version: "v2",
        versioning: details.merge("versioningScheme" => scheme),
      )
    end
    # The original, from before there were versions
    azure.add_api("d", path: "d", versioning: { "versioningScheme" => "Segment" })
    sync

    details =
      DiscourseApim::Api
        .where(azure_id: %w[a b c d])
        .order(:azure_id)
        .pluck(:name, :base_url, :version_query, :version_header)
    expect(details).to eq(
      [
        ["A API v2", "https://example.azure-api.net/a/v2", nil, nil],
        ["B API v2", "https://example.azure-api.net/b", "api-version=v2", nil],
        ["C API v2", "https://example.azure-api.net/c", nil, "Api-Version: v2"],
        ["D API", "https://example.azure-api.net/d", nil, nil],
      ],
    )
  end

  describe "each API's endpoints" do
    before do
      azure.add_endpoint("growth", "post", "/calculate", id: "calculate", summary: "Work it out")
      azure.add_endpoint("growth", "get", "/references", id: "references", summary: "References")
      described_class.new.catalogue
    end

    let(:calculate) { DiscourseApim::Operation.find_by!(azure_id: "calculate") }

    it "are updated without losing what admins have chosen" do
      calculate.update!(custom_example: { body: { "height" => 80 } })
      azure.definitions["growth"]["paths"]["/calculate"]["post"]["summary"] = "Calculate"
      azure.definitions["growth"]["paths"].delete("/references")
      described_class.new.catalogue

      expect(DiscourseApim::Operation.all).to contain_exactly(calculate)
      expect(calculate.reload).to have_attributes(
        name: "Calculate",
        label: "POST /calculate",
        custom_example: {
          "body" => {
            "height" => 80,
          },
        },
      )
      expect(DiscourseApim::Definition.sole.document).to include("Calculate")
    end

    it "are only read again if they've changed, or we have" do
      calculate.update!(name: "As it was")
      described_class.new.catalogue
      expect(calculate.reload.name).to eq("As it was")

      stub_const(DiscourseApim::DefinitionParser, "VERSION", 1000) { described_class.new.catalogue }
      expect(calculate.reload.name).not_to eq("As it was")
    end

    it "are kept if Azure can't give us them, and forgotten with their API" do
      document = azure.definitions.delete("growth")
      described_class.new.catalogue
      expect(DiscourseApim::Operation.count).to eq(2)

      azure.definitions["growth"] = document
      azure.list_apis.clear
      described_class.new.catalogue
      expect(DiscourseApim::Operation.count).to eq(0)
      expect(DiscourseApim::Definition.count).to eq(0)
    end

    it "aren't asked for when it's not that kind of API" do
      azure.add_api("chat", path: "chat", type: "websocket")
      azure.expects(:api_definition).with(api: "growth").once.returns({})

      described_class.new.catalogue
    end
  end

  it "ignores limits it can't read" do
    limits = ->(policy) do
      xml = "<policies><inbound>#{policy}</inbound></policies>"
      described_class.policy_limits(xml).compact
    end

    expect(described_class.policy_limits(nil)).to eq({})
    expect(limits["<quota-by-key calls='5' renewal-period='60' />"]).to eq({})
    expect(limits["<quota calls='{{free-calls}}' renewal-period='2592000' />"]).to eq({})
    expect(limits["<quota bandwidth='500' renewal-period='3600' />"]).to eq({})
    expect(limits["<rate-limit calls='5' renewal-period='60' />"]).to eq(
      rate_calls: 5,
      rate_seconds: 60,
    )
  end

  it "updates the latest figures without counting twice" do
    azure.record(sid, Time.utc(2026, 12, 22, 14, 5), success: 3)
    2.times { sync }
    azure.record(sid, Time.utc(2026, 12, 22, 14, 20), success: 4)
    sync

    expect(usage(hourly: true)).to eq(Time.utc(2026, 12, 22, 14) => 7)
    expect(usage(hourly: false)).to eq(Time.utc(2026, 12, 22) => 7)
    expect(key(sid).last_called_at).to eq_time(Time.utc(2026, 12, 22, 14, 20))
  end

  it "picks up calls that take hours to reach the logs" do
    azure.record(sid, Time.utc(2026, 12, 22, 14, 5), success: 3)
    sync
    azure.record(sid, Time.utc(2026, 12, 22, 10, 5), success: 1)
    sync

    expect(usage(hourly: true).values).to eq([1, 3])
    expect(usage(hourly: false).values).to eq([4])
    expect(key(sid).last_called_at).to eq_time(Time.utc(2026, 12, 22, 14, 5))
  end

  it "fetches everything in the logs the first time, but only the hours it keeps" do
    azure.first_logged_call = Time.utc(2025, 6, 1, 9, 30)
    azure.record(sid, Time.utc(2025, 6, 1, 9, 30), success: 8)
    azure.record(sid, Time.utc(2026, 12, 1, 9, 30), success: 5)
    sync

    expect(usage(hourly: false)).to eq(Time.utc(2025, 6, 1) => 8, Time.utc(2026, 12, 1) => 5)
    expect(usage(hourly: true)).to eq(Time.utc(2026, 12, 1, 9) => 5)
    expect(described_class.known_from).to eq_time(Time.utc(2025, 6, 1, 9, 30))
  end

  it "fills the gap after an outage" do
    sync
    azure.record(sid, Time.utc(2026, 12, 22, 20, 5), success: 1)
    azure.record(sid, Time.utc(2027, 2, 9, 9, 5), success: 2)
    freeze_time Time.utc(2027, 2, 10, 8)
    sync

    expect(usage(hourly: false).values).to eq([1, 2])
    expect(usage(hourly: true).values).to eq([2])
  end

  describe "what went wrong" do
    def errors
      DiscourseApim::CallError.order(:starts_at, :code).pluck(
        :starts_at,
        :operation_azure_id,
        :code,
        :reason,
        :calls,
      )
    end

    it "is added up by day, endpoint and cause, without counting twice" do
      azure.record_error(sid, Time.utc(2026, 12, 21, 9), 422, operation: "calculate", calls: 2)
      azure.record_error(sid, Time.utc(2026, 12, 21, 11), 422, operation: "calculate")
      azure.record_error(sid, Time.utc(2026, 12, 22, 14), 403, reason: "QuotaExceeded")
      azure.record_error("deleted-key", Time.utc(2026, 12, 22, 14), 500)
      2.times { sync }

      expect(errors).to eq(
        [
          [Time.utc(2026, 12, 21), "calculate", 422, "", 3],
          [Time.utc(2026, 12, 22), "", 403, "QuotaExceeded", 1],
        ],
      )
      expect(DiscourseApim::CallError.first.last_at).to eq_time(Time.utc(2026, 12, 21, 11))
    end

    it "is found for sites that were only counting calls before" do
      azure.record_error(sid, Time.utc(2026, 12, 2), 422)
      sync
      DiscourseApim::CallError.delete_all
      %w[errors_synced_at errors_known_from].each do |name|
        PluginStore.remove("discourse-apim", name)
      end
      azure.first_logged_call = Time.utc(2026, 12, 10)
      azure.record_error(sid, Time.utc(2026, 12, 12), 422)
      sync

      expect(errors.map(&:first)).to include(Time.utc(2026, 12, 12))
      expect(described_class.errors_known_from).to eq_time(Time.utc(2026, 12, 10))
      expect(described_class.known_from).to eq_time(Time.utc(2025, 12, 1))
    end
  end

  it "adds up calls to each endpoint by day, without counting twice" do
    azure.record(sid, Time.utc(2026, 12, 21, 9), operation: "calculate", success: 2)
    azure.record(sid, Time.utc(2026, 12, 22, 9), operation: "calculate", success: 3)
    azure.record(sid, Time.utc(2026, 12, 22, 13), operation: "calculate", other: 4)
    azure.record("deleted-key", Time.utc(2026, 12, 22, 13), operation: "calculate", success: 9)
    2.times { sync }

    columns = %i[starts_at api_azure_id operation_azure_id calls]
    expect(DiscourseApim::EndpointUsage.order(:starts_at).pluck(*columns)).to eq(
      [
        [Time.utc(2026, 12, 21), "growth", "calculate", 2],
        [Time.utc(2026, 12, 22), "growth", "calculate", 7],
      ],
    )
  end

  describe "how each API did" do
    def figures
      columns = %i[date calls failed slow keys_used keys_failed average_ms]
      DiscourseApim::ApiUsage.where(api_azure_id: "growth").order(:date).pluck(*columns)
    end

    before do
      azure.add_account("other", email: "other@example.org")
      azure.record(sid, Time.utc(2026, 12, 21, 9), success: 6, ms: 100)
      azure.record(sid, Time.utc(2026, 12, 21, 23, 59), other: 1, ms: 100)
      azure.record("free-other", Time.utc(2026, 12, 21, 12), failed: 2, ms: 1500)
      azure.record("free-other", Time.utc(2026, 12, 22, 9), success: 4, ms: 50)
    end

    it "is added up by day, without counting twice" do
      2.times { sync }

      expect(figures).to eq(
        [
          [Date.new(2026, 12, 21), 9, 2, 2, 2, 1, 3700 / 9.0],
          [Date.new(2026, 12, 22), 4, 0, 0, 1, 0, 50],
        ],
      )
    end

    it "is forgotten along with the API" do
      azure.add_api("maps", path: "maps")
      azure.record(sid, Time.utc(2026, 12, 21, 9), api: "maps", success: 3)
      azure.record(sid, Time.utc(2026, 12, 21, 9), api: "gone", success: 3)
      sync
      expect(DiscourseApim::ApiUsage.distinct.pluck(:api_azure_id)).to contain_exactly(
        "growth",
        "maps",
      )

      azure.list_apis.reject! { |api| api["name"] == "maps" }
      described_class.new.catalogue
      expect(DiscourseApim::ApiUsage.distinct.pluck(:api_azure_id)).to eq(["growth"])

      # More likely a fault
      azure.list_apis.clear
      described_class.new.catalogue
      expect(DiscourseApim::ApiUsage.count).to eq(2)
    end

    it "is only how many calls there were and how long they took, if it can't read the logs" do
      hide_logs
      2.times { sync }

      expect(figures).to eq(
        [
          [Date.new(2026, 12, 21), 9, nil, nil, nil, nil, 3700 / 9.0],
          [Date.new(2026, 12, 22), 4, nil, nil, nil, nil, 50],
        ],
      )
    end

    it "is filled in from the logs once it can read them, and kept if it can't again" do
      hide_logs
      sync
      show_logs
      sync
      expect(figures.map { |day| day[2] }).to eq([2, 0])

      hide_logs
      freeze_time Time.utc(2026, 12, 23, 14)
      azure.record(sid, Time.utc(2026, 12, 23, 9), success: 1)
      sync
      expect(figures.map { |day| day[2] }).to eq([2, nil, nil])

      show_logs
      sync
      expect(figures.map { |day| day[2] }).to eq([2, 0, 0])
    end

    it "is read again from the start if the first of Azure's reports fail part way" do
      azure.add_api("maps", path: "maps")
      azure.record(sid, Time.utc(2025, 6, 1, 9), api: "maps", success: 3)
      hide_logs
      read = azure.method(:reported_api_history)
      azure.define_singleton_method(:reported_api_history) do |api:, **range|
        raise DiscourseApim::AzureApim::Error.new("Timed out") if api == "maps"
        read.call(api:, **range)
      end
      expect(described_class.run).to eq(false)

      azure.define_singleton_method(:reported_api_history, &read)
      expect(described_class.run).to eq(true)
      expect(DiscourseApim::ApiUsage.find_by(api_azure_id: "maps")).to have_attributes(
        date: Date.new(2025, 6, 1),
        calls: 3,
      )
    end
  end

  it "tells people when a new key's first call arrives" do
    owner = Fabricate(:user, email: "customer@example.org")
    sync
    messages = -> { MessageBus.track_publish(key(sid).channel) { sync } }

    expect(messages.call).to be_empty
    azure.record(sid, Time.utc(2026, 12, 22, 14), success: 1)
    expect(messages.call.sole.user_ids).to eq([owner.id])
    azure.record(sid, Time.utc(2026, 12, 22, 14, 10), success: 1)
    expect(messages.call).to be_empty
  end

  it "starts again if the first time fails part way" do
    azure.record(sid, Time.utc(2025, 12, 5), success: 1)
    azure.record(sid, Time.utc(2026, 12, 20), success: 2)
    fetch = azure.method(:usage)
    azure.define_singleton_method(:usage) do |from:, **options|
      raise DiscourseApim::AzureApim::Error.new("Timed out") if from > Time.utc(2026, 6, 1)
      fetch.call(from: from, **options)
    end
    expect(described_class.run).to eq(false)
    expect(described_class.last_synced_at).to be_nil

    azure.define_singleton_method(:usage, &fetch)
    expect(described_class.run).to eq(true)
    expect(usage(hourly: false).values).to eq([1, 2])
  end

  describe "when it can't read the logs" do
    before { hide_logs }

    it "uses Azure's reports instead" do
      azure.record(sid, Time.utc(2025, 6, 1, 9, 30), success: 8)
      azure.record(sid, Time.utc(2026, 12, 21, 9, 5), success: 2, other: 1)
      azure.record(sid, Time.utc(2026, 12, 21, 9, 50), success: 3)
      azure.record(sid, Time.utc(2026, 12, 22, 14, 5), success: 4)

      2.times { expect(described_class.run).to eq(true) }
      expect(usage(hourly: false)).to eq(
        Time.utc(2025, 6, 1) => 8,
        Time.utc(2026, 12, 21) => 5,
        Time.utc(2026, 12, 22) => 4,
      )
      expect(usage(hourly: true)).to eq(
        Time.utc(2026, 12, 21, 9) => 5,
        Time.utc(2026, 12, 22, 14) => 4,
      )
      expect(described_class.known_from).to eq_time(Time.utc(2025, 6, 1))
      expect(described_class).to have_attributes(
        up_to_date?: true,
        last_error: nil,
        logs_problem: "No logs",
        errors_known_from: nil,
      )
    end

    it "knows where its figures start, even if there weren't any at first" do
      sync
      expect(described_class.known_from).to be_nil

      azure.record(sid, Time.utc(2026, 12, 22, 14, 35), success: 1)
      freeze_time Time.utc(2026, 12, 22, 14, 40)
      sync
      expect(described_class.known_from).to eq_time(Time.utc(2026, 12, 22))
    end

    it "goes back to the logs once it can, without losing what's older than them" do
      azure.record(sid, Time.utc(2025, 6, 1, 9, 30), success: 8)
      azure.record(sid, Time.utc(2026, 12, 1, 9, 30), success: 5)
      sync
      # The reports can be a few calls short
      key(sid).usages.where(starts_at: Time.utc(2026, 12, 1)..).update_all(success: 4)

      show_logs
      azure.record_error(sid, Time.utc(2026, 12, 2, 9), 422)
      sync
      expect(usage(hourly: false)).to eq(
        Time.utc(2025, 6, 1) => 8,
        Time.utc(2026, 12, 1) => 5,
        Time.utc(2026, 12, 2) => 0,
      )
      expect(usage(hourly: true).values).to eq([5, 0])
      expect(DiscourseApim::CallError.sole.code).to eq(422)
      expect(described_class.logs_problem).to be_nil
      expect(described_class.known_from).to eq_time(Time.utc(2025, 6, 1))
      expect(described_class.errors_known_from).to eq_time(Time.utc(2025, 12, 1))

      # and keeps going if it can't again
      hide_logs
      azure.record(sid, Time.utc(2026, 12, 22, 14, 5), success: 6)
      sync
      expect(usage(hourly: true).values).to eq([5, 0, 6])
      expect(described_class.logs_problem).to eq("No logs")
    end

    it "asks for as few reports as it can" do
      reports = []
      %i[reported_usage reported_history].each do |name|
        report = azure.method(name)
        azure.define_singleton_method(name) do |**options|
          reports << name
          report.call(**options)
        end
      end

      # One for each key is fewer than one for each day in three years
      sync
      expect(reports).to eq([:reported_history])

      reports.clear
      3.times { |n| azure.add_account("other#{n}", email: "other#{n}@example.org") }
      azure.record("free-other1", Time.utc(2026, 12, 22, 9), success: 3)
      freeze_time Time.utc(2026, 12, 22, 14, 40)
      sync
      # Today for all of them, then each hour for the only one that's been used
      expect(reports).to eq(%i[reported_usage reported_history])
      expect(key("free-other1").usages.order(:hourly).pluck(:hourly, :success)).to eq(
        [[false, 3], [true, 3]],
      )
    end

    it "works out when a key was last used from the number of calls going up" do
      azure.record(sid, Time.utc(2026, 12, 22, 14, 5), success: 1)
      sync
      last_call = -> { key(sid).last_called_at }
      expect(last_call.call).to eq_time(Time.utc(2026, 12, 22, 14))

      azure.record(sid, Time.utc(2026, 12, 22, 14, 38), success: 1)
      freeze_time Time.utc(2026, 12, 22, 14, 40)
      sync
      expect(last_call.call).to eq_time(Time.utc(2026, 12, 22, 14, 40))

      freeze_time Time.utc(2026, 12, 22, 14, 50)
      sync
      expect(last_call.call).to eq_time(Time.utc(2026, 12, 22, 14, 40))

      # After a gap, it can only tell which hour it was in
      azure.record(sid, Time.utc(2026, 12, 22, 17, 5), success: 1)
      freeze_time Time.utc(2026, 12, 22, 17, 20)
      sync
      expect(last_call.call).to eq_time(Time.utc(2026, 12, 22, 17))
    end

    it "still copies keys if there are no reports either, and says how to fix the logs" do
      azure.stubs(:reported_history).raises(DiscourseApim::AzureApim::Error.new("Retired"))

      expect(described_class.run).to eq(false)
      expect(described_class.last_error).to eq("No logs")
      expect(described_class.keys_synced_at).to eq_time(Time.now)
      expect(DiscourseApim::Health.for([key(sid)]).values.sole).to have_attributes(
        status: "unknown",
        allowance: nil,
      )
    end

    it "doesn't use them for anything else that goes wrong" do
      azure.stubs(:first_logged_call).raises(DiscourseApim::AzureApim::Error.new("Timed out"))
      azure.expects(:reported_history).never

      expect(described_class.run).to eq(false)
      expect(described_class.last_error).to eq("Timed out")
    end
  end

  it "starts afresh when it's pointed at a different service" do
    azure.record(sid, Time.now, success: 1)
    sync
    SiteSetting.discourse_apim_azure_client_id = "new-login"
    expect(described_class.keys_synced_at).to be_present

    SiteSetting.discourse_apim_azure_service_name = "other"
    expect(described_class.keys_synced_at).to be_nil

    azure.subscriptions.clear
    azure.add_account("someone", email: "someone@example.org")
    sync
    expect(DiscourseApim::Key.pluck(:azure_id)).to eq(["free-someone"])
    expect(DiscourseApim::Usage.count).to eq(0)
    expect(DiscourseApim::ApiUsage.count).to eq(0)
  end

  it "forgets keys that are deleted from Azure" do
    azure.add_account("other", email: "other@example.org")
    azure.record(sid, Time.now, success: 1)
    sync
    key(sid).notices.suspended.create!(reason: "Unpaid", user: Fabricate(:admin))
    ask_if_needed(key(sid), by: Fabricate(:admin))
    azure.subscriptions.delete(sid)
    sync

    expect(DiscourseApim::Key.pluck(:azure_id)).to eq(["free-other"])
    expect(DiscourseApim::Usage.count).to eq(0)
    expect(DiscourseApim::OwnerNotice.count).to eq(0)
    expect(DiscourseApim::IdleCheck.count).to eq(0)
  end

  it "closes requests to move keys that are deleted from Azure" do
    azure.add_account("other", email: "other@example.org")
    sync
    ann = Fabricate(:user)
    key(sid).update!(user: ann)
    plan_request = ask_for_plan(key(sid), by: ann)
    azure.subscriptions.delete(sid)
    sync

    expect(plan_request.reload).to be_ignored
  end

  it "keeps a key on the plan your team moves it to while it's asking Azure for the list" do
    sync
    before = azure.list_subscriptions.deep_dup
    azure
      .stubs(:list_subscriptions)
      .with do
        DiscourseApim::Key::MoveToPlan.call(
          guardian: Fabricate(:admin).guardian,
          params: {
            key_id: key(sid).id,
            plan_id: "paid",
          },
        )
      end
      .returns(before)
    sync
    expect(key(sid).name).to eq("Paid")

    azure.unstub(:list_subscriptions)
    freeze_time 10.minutes.from_now
    sync
    expect(key(sid)).to have_attributes(
      name: "Paid",
      plan_changed_at: eq_time(Time.utc(2026, 12, 22, 14, 30)),
    )
  end

  it "leaves a key off if your team suspends it while it's asking Azure for the list" do
    sync
    before = azure.list_subscriptions.deep_dup
    azure
      .stubs(:list_subscriptions)
      .with do
        DiscourseApim::Key::Suspend.call(
          guardian: Fabricate(:admin).guardian,
          params: {
            key_id: key(sid).id,
            reason: "Your contract has ended.",
          },
        )
      end
      .returns(before)
    sync
    expect(key(sid)).to have_attributes(state: "suspended", notice: be_suspended)

    azure.unstub(:list_subscriptions)
    freeze_time 10.minutes.from_now
    sync
    expect(key(sid)).to have_attributes(state: "suspended", notice: be_suspended)
  end

  it "forgets why your team suspended a key once it's been turned back on in Azure" do
    sync
    DiscourseApim::Key::Suspend.call(
      guardian: Fabricate(:admin).guardian,
      params: {
        key_id: key(sid).id,
        reason: "Your contract has ended.",
      },
    )
    azure.change_subscription_state(sid:, state: "active")
    freeze_time 10.minutes.from_now
    sync

    expect(key(sid)).to have_attributes(state: "active", open_notices: [])
  end

  it "stops waiting to hear if a key's needed once it's used, or turned off in Azure" do
    azure.add_account("other", email: "other@example.org")
    sync
    checks =
      [sid, "free-other"].map { |azure_id| ask_if_needed(key(azure_id), by: Fabricate(:admin)) }
    azure.record(sid, 1.minute.from_now, success: 1)
    azure.change_subscription_state(sid: "free-other", state: "suspended")
    freeze_time 10.minutes.from_now
    # Usage is copied after keys, so it takes another update to notice
    2.times { sync }

    expect(checks.map { |check| check.reload.outcome }).to eq(%w[used closed])
  end

  it "keeps a key that someone gets while it's asking Azure for the list" do
    sync
    newcomer = Fabricate(:user)
    before = azure.list_subscriptions
    azure
      .stubs(:list_subscriptions)
      .with do
        DiscourseApim::Key::Action::FindOrCreate.call(
          owner: newcomer,
          plan: DiscourseApim::Plan.find_by(azure_id: "free"),
        )
      end
      .returns(before)
    sync

    expect(DiscourseApim::Key.owned_by(newcomer).count).to eq(1)
  end

  it "keeps a key for someone your team has invited, instead of giving it to its contact" do
    sync
    invite = Fabricate(:invite, email: "jo@clinic.example")
    key(sid).update!(invited_email: invite.email, invited_by: invite.invited_by)
    Fabricate(:user, email: "customer@example.org")
    sync

    expect(key(sid)).to have_attributes(owner: nil, invited_email: invite.email)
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

    expect(described_class.run).to eq(false)
    expect(DiscourseApim::Key.count).to eq(1)
  end

  it "keeps what it has when Azure fails, and says so" do
    sync
    azure.stubs(:list_subscriptions).raises(
      DiscourseApim::AzureApim::Error.new("Forbidden", "AuthorizationFailed"),
    )

    expect(described_class.run).to eq(false)
    expect(described_class.last_error).to eq("Forbidden")
    expect(DiscourseApim::Key.count).to eq(1)

    azure.unstub(:list_subscriptions)
    described_class.run
    expect(described_class.last_error).to be_nil
  end
end
