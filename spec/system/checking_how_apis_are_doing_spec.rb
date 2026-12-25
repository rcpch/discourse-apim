# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe "Checking how APIs are doing" do
  fab!(:analyst, :user)
  fab!(:team) { Fabricate(:group, users: [analyst]) }

  let(:azure) { FakeAzure.new }
  let(:health_page) { PageObjects::Pages::ApimApiHealth.new }

  before do
    SiteSetting.discourse_apim_dashboard_groups = team.id.to_s
    set_up_apim
    azure.add_api("maps", path: "maps")
    sync
  end

  it "shows the team which ones have a problem, and what's happened before" do
    add_api_usage([*4..100, *102..364], average_ms: 300)
    add_api_usage(1..3, average_ms: 1450, failed: 1, slow: 90)
    add_api_usage(101, average_ms: 300, calls: 200, failed: 50, keys_failed: 3)
    add_api_usage(0..364, api: "maps", calls: 5000)
    sign_in(analyst)

    health_page.open_from_dashboard
    expect(health_page).to have_count_in_tab(1)
    expect(health_page).to have_api("Growth API", "Slower than usual.*since.*99.5%.*3 failed")
    expect(health_page).to have_api("Maps API", "As usual.*35,000.*100%.*0.04 seconds")
    expect(health_page).to have_problem(1, "Growth API.*Since.*1.45 seconds.*usually take 0.3")
    expect(health_page).to have_problem(
      2,
      "25% of calls failed \\(50 of 200\\). It affected 3 of the 4 keys in use",
    )
  end

  it "shows the team a long list of problems a few at a time" do
    add_api_usage((1..23).step(2), failed: 50, keys_failed: 4)
    add_api_usage((0..24).step(2))
    sign_in(analyst)

    health_page.open_from_dashboard
    expect(health_page).to have_problems(count: 10)

    health_page.show_more_problems
    expect(health_page).to have_problems(count: 12)
    expect(health_page).to have_focused_problem(11)
  end

  it "doesn't guess how many calls failed if it can't read Azure's logs" do
    add_api_usage(0..60, failed: nil, slow: nil, keys_used: nil, keys_failed: nil)
    sign_in(analyst)

    health_page.open_from_dashboard
    expect(health_page).to have_api("Growth API", "As usual.*700.*0.04 seconds")
    expect(health_page).to have_no_failures_column
    expect(health_page).to have_no_problems
  end
end
