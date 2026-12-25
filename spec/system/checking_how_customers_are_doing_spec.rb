# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe "Checking how customers are doing" do
  fab!(:admin)
  fab!(:analyst, :user)
  fab!(:team) { Fabricate(:group, users: [analyst]) }

  let(:azure) { FakeAzure.new }
  let(:health) { PageObjects::Pages::ApimCustomerHealth.new }
  let(:dashboard) { PageObjects::Pages::ApimDashboard.new }
  let(:customer_window) { PageObjects::Modals::ApimCustomer.new }

  before do
    set_up_apim
    SiteSetting.navigation_menu = "sidebar"
    SiteSetting.discourse_apim_dashboard_groups = team.id.to_s
    azure.add_account("clinic", email: "it@clinic.example")
    azure.add_account("council", email: "it@council.example", product: "paid")
    azure.add_account("app", email: "dev@app.example", product: "paid")
    azure.add_account("app2", email: "test@app.example")
    sync
    DiscourseApim::Plan.find_by!(azure_id: "paid").update!(guide_calls_per_month: 2000)
    add_calls("free-clinic", 1..5, 20)
    add_blocked("free-clinic", 1, 40)
    add_calls("paid-council", 1..5, 100)
    add_calls("paid-app", 1..5, 50)
    add_calls("free-app2", 1..5, 10)
  end

  it "shows the team how everyone's doing, on one page they can search" do
    sign_in(analyst)
    health.open_from_dashboard

    expect(dashboard).to have_link_in_sidebar
    expect(health).to have_figure("Calls, last 12 months", "900", "3 organisations")
    expect(health).to have_figure("Free", "100", "1 organisation")
    expect(health).to have_calls("council.example", "500")
    expect(health).to have_limit("council.example", "of 2,000 guide")
    expect(health).to have_step("clinic.example", "Offer a bigger plan")
    expect(health).to have_chart("clinic.example")
    # That's for whoever manages the dashboard
    expect(health).to have_no_missing_details

    health.filter_by("free")
    expect(health).to have_only_organisation("clinic.example")
    expect(health).to have_content("Showing 1 of 3 organisations.")

    health.filter_by("all").search_for("TEST@app")
    expect(health).to have_only_organisation("app.example")
    health.search_for("nobody")
    expect(health).to have_no_matches
  end

  it "keeps up with what's recorded about each key" do
    sign_in(admin)
    health.open
    expect(health).to have_missing_details

    health.open_key("dev@app.example")
    customer_window.choose_agreed("Paying")
    customer_window.fill_in(organisation: "Westford Apps", purpose: "An app for parents")
    customer_window.save
    expect(customer_window).to have_saved
    customer_window.close

    expect(health).to have_organisation("Westford Apps", "An app for parents")
    expect(health).to have_agreement("Westford Apps", "Paying")
    expect(health).to have_keys("Westford Apps", count: 2)
    expect(health).to have_focused_key("dev@app.example")
    expect(health).to have_figure("Paying", "300", "1 organisation")
  end

  it "says who to talk to on the forum if there's nobody to email" do
    hospital =
      Fabricate(
        :group,
        name: "hospital",
        full_name: "Northshire Hospital",
        users: [Fabricate(:user)],
      )
    key("paid-council").update!(group: hospital, assigned: true, azure_user_email: nil)
    key("free-clinic").update!(
      user: Fabricate(:user, username: "Jane"),
      assigned: true,
      azure_user_email: nil,
      display_name: "Eastvale Clinic",
    )
    sign_in(analyst)
    health.open

    expect(health).to have_forum_link(
      "Northshire Hospital",
      "People in hospital",
      href: "/g/hospital",
    )
    expect(health).to have_forum_link("Eastvale Clinic", "@Jane", href: "/u/jane")
  end

  it "keeps people's place when they take one of their own systems off it" do
    sign_in(admin)
    health.open.open_key("council.example")
    customer_window.choose_agreed("Our own")
    customer_window.save
    expect(customer_window).to have_saved
    customer_window.close

    expect(health).to have_no_organisation("council.example")
    expect(health).to have_focused_key("dev@app.example")
  end
end
