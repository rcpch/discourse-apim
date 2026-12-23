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
      DiscourseApim::DefinitionParser.any_instance.expects(:operations).never
      described_class.new.catalogue

      stub_const(DiscourseApim::DefinitionParser, "VERSION", 1000) do
        DiscourseApim::DefinitionParser.any_instance.expects(:operations).once.returns([])
        described_class.new.catalogue
      end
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
      raise AzureAPIMError.new("Timed out") if from > Time.utc(2026, 6, 1)
      fetch.call(from: from, **options)
    end
    expect(described_class.run).to eq(false)
    expect(described_class.last_synced_at).to be_nil

    azure.define_singleton_method(:usage, &fetch)
    expect(described_class.run).to eq(true)
    expect(usage(hourly: false).values).to eq([1, 2])
  end

  it "still copies keys when it can't read the logs" do
    azure.stubs(:first_logged_call).raises(AzureAPIMError.new("No logs"))

    expect(described_class.run).to eq(false)
    expect(described_class.last_error).to eq("No logs")
    expect(described_class.keys_synced_at).to eq_time(Time.now)
    expect(DiscourseApim::Health.for([key(sid)]).values.sole).to have_attributes(
      status: "unknown",
      allowance: nil,
    )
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

  it "keeps a key that someone gets while it's asking Azure for the list" do
    sync
    newcomer = Fabricate(:user)
    before = azure.list_subscriptions
    azure
      .stubs(:list_subscriptions)
      .with do
        DiscourseApim::SignUp.new(newcomer, DiscourseApim::Plan.find_by(azure_id: "free")).run
      end
      .returns(before)
    sync

    expect(DiscourseApim::Key.owned_by(newcomer).count).to eq(1)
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
    azure.stubs(:list_subscriptions).raises(AzureAPIMError.new("Forbidden", "AuthorizationFailed"))

    expect(described_class.run).to eq(false)
    expect(described_class.last_error).to eq("Forbidden")
    expect(DiscourseApim::Key.count).to eq(1)

    azure.unstub(:list_subscriptions)
    described_class.run
    expect(described_class.last_error).to be_nil
  end
end
