# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::TeamNotice do
  let(:azure) { FakeAzure.new }

  fab!(:member, :user)
  fab!(:team) { Fabricate(:group, users: [member]) }
  fab!(:jane) { Fabricate(:user, name: "Jane Smith", email: "jane@example.org") }

  before do
    set_up_apim
    SiteSetting.discourse_apim_team_group = team.id
    SiteSetting.discourse_apim_dashboard_groups = team.id.to_s
    azure.add_account("jane", email: jane.email)
    azure.add_account("clinic", email: "clinic@example.com")
  end

  def told(user = member)
    user.notifications.order(:id).map(&:data_hash)
  end

  def properties(sid)
    azure.subscriptions[sid]["properties"]
  end

  it "says nothing the first time, when every key is new" do
    sync
    expect(told).to be_empty
    sync
    expect(told).to be_empty
  end

  it "says what's been changed in Azure" do
    sync
    properties("free-jane")["state"] = "suspended"
    sync
    expect(told.sole).to include(
      "kind" => "team.suspended",
      "customer" => "Jane Smith",
      "key_name" => "Free",
      "path" => "/apim?key=#{key("free-jane").id}",
    )
    expect(member.notifications.sole.high_priority).to eq(false)

    properties("free-jane")["state"] = "active"
    properties("free-jane")["scope"] = "/products/paid"
    azure.add_account("new", email: "new@example.org", product: "paid")
    azure.subscriptions.delete("free-clinic")
    sync
    expect(told.drop(1)).to contain_exactly(
      include("kind" => "team.active", "customer" => "Jane Smith"),
      include("kind" => "team.moved", "from" => "Free", "key_name" => "Paid"),
      include("kind" => "team.created", "customer" => "new@example.org"),
      include("kind" => "team.deleted", "customer" => "clinic@example.com", "path" => "/apim"),
    )

    sync
    expect(told.size).to eq(5)
  end

  it "sends lots of changes as one" do
    sync
    6.times { |i| azure.add_account("new#{i}", email: "new#{i}@example.org") }
    sync

    expect(told).to eq([{ "kind" => "team.several", "number" => 6, "path" => "/apim" }])
  end

  describe ".api_problems" do
    before do
      freeze_time Time.utc(2026, 12, 24, 14, 30)
      azure.add_api("maps", path: "maps")
      sync
      add_api_usage(4..60, average_ms: 300)
      add_api_usage(1..3, average_ms: 900)
    end

    # Calls to one of them failing today
    def fail_now(api, failed: 50)
      add_api_usage(0, api:, failed:, keys_failed: 4)
    end

    it "says when one starts, but only once however long it lasts" do
      described_class.api_problems
      expect(told.sole).to eq(
        "kind" => "team.api_slow",
        "api" => "Growth API",
        "path" => "/apim/api-health",
      )

      6.times do
        freeze_time 1.day.from_now
        described_class.api_problems
      end
      expect(told.size).to eq(1)
    end

    it "says when it gets worse, but not when it gets better" do
      described_class.api_problems
      fail_now("growth")
      described_class.api_problems
      expect(told.map { |notice| notice["kind"] }).to eq(%w[team.api_slow team.api_failing])

      DiscourseApim::ApiUsage.where(date: Date.current).delete_all
      described_class.api_problems
      expect(told.size).to eq(2)
    end

    it "doesn't say so again if calls stop and start failing, unless it's been all right for a day" do
      fail_now("maps")
      described_class.api_problems
      maps = DiscourseApim::ApiUsage.find_by(api_azure_id: "maps")
      [0, 50].each do |failed|
        maps.update!(failed:)
        described_class.api_problems
      end
      expect(told.count { |notice| notice["api"] == "Maps API" }).to eq(1)

      freeze_time 1.day.from_now
      add_api_usage(0, api: "maps")
      described_class.api_problems
      freeze_time 1.day.from_now
      fail_now("maps")
      described_class.api_problems
      expect(told.count { |notice| notice["api"] == "Maps API" }).to eq(2)
    end

    it "sends lots at once as one" do
      5.times do |i|
        azure.add_api("api#{i}", path: "api#{i}")
        fail_now("api#{i}")
      end
      DiscourseApim::Sync.new.catalogue
      described_class.api_problems

      expect(told).to eq(
        [{ "kind" => "team.api_several", "number" => 6, "path" => "/apim/api-health" }],
      )
    end

    it "waits until there's a team to tell" do
      SiteSetting.discourse_apim_team_group = ""
      described_class.api_problems
      SiteSetting.discourse_apim_team_group = team.id
      described_class.api_problems

      expect(told.size).to eq(1)
    end
  end

  it "only tells people who can see the dashboard, if there's a team" do
    outsider = Fabricate(:user)
    team.add(outsider)
    SiteSetting.discourse_apim_dashboard_groups = Fabricate(:group, users: [member]).id.to_s
    sync
    suspend = ->(state) do
      properties("free-jane")["state"] = state
      sync
    end

    suspend.call("suspended")
    expect(told.size).to eq(1)
    expect(told(outsider)).to be_empty

    SiteSetting.discourse_apim_team_notices = false
    suspend.call("active")
    SiteSetting.discourse_apim_team_notices = true
    SiteSetting.discourse_apim_team_group = ""
    suspend.call("suspended")
    expect(told.size).to eq(1)
  end
end
