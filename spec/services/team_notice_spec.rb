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
