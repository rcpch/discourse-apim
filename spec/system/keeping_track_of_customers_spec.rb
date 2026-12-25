# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe "Keeping track of customers" do
  fab!(:admin)
  fab!(:analyst, :user)
  fab!(:team) { Fabricate(:group, users: [analyst]) }
  fab!(:hospital) { Fabricate(:group, name: "hospital", full_name: "Northshire Hospital") }

  let(:azure) { FakeAzure.new }
  let(:dashboard) { PageObjects::Pages::ApimDashboard.new }
  let(:customer_window) { PageObjects::Modals::ApimCustomer.new }
  let(:plan_window) { PageObjects::Modals::ApimPlan.new }
  let(:report_choice) { PageObjects::Components::ApimReportChoice.new }
  let(:user_menu) { PageObjects::Components::UserMenu.new }

  before do
    set_up_apim
    SiteSetting.navigation_menu = "sidebar"
    SiteSetting.discourse_apim_dashboard_groups = team.id.to_s

    azure.add_account("northshire", email: "it@northshire.example", product: "paid")
    azure.add_account("clinic", email: "clinic@example.com")
    azure.record("paid-northshire", 2.hours.ago, success: 900)
    azure.record("free-clinic", 1.hour.ago, success: 250)
    sync
  end

  it "shows the chosen group every customer, without letting them change anything" do
    sign_in(analyst)
    dashboard.open_from_sidebar
    expect(dashboard).to have_customer_needing_attention("clinic@example.com")
    expect(dashboard).to have_customers("it@northshire.example", "clinic@example.com")
    expect(dashboard).to have_no_way_to_edit_plans

    dashboard.search_for("northshire")
    expect(dashboard).to have_customers("it@northshire.example")
    expect(dashboard).to have_customer("it@northshire.example", "900")

    dashboard.open_customer("it@northshire.example")
    expect(customer_window).to have_chart
    expect(customer_window).to have_no_way_to_change_details
  end

  it "takes the team from a notification to the customer it's about" do
    SiteSetting.discourse_apim_team_group = team.id
    azure.subscriptions["paid-northshire"]["properties"]["state"] = "suspended"
    azure.subscriptions["free-clinic"]["properties"]["displayName"] = "<b>Clinic</b>"
    azure.subscriptions["free-clinic"]["properties"]["scope"] = "/products/paid"
    sync
    sign_in(analyst)

    visit("/")
    user_menu.open
    expect(dashboard).to have_notification("<b>Clinic</b>", "Moved from Free to Paid in Azure")
    dashboard.open_notification("it@northshire.example")
    expect(customer_window).to have_content("it@northshire.example")
    expect(customer_window).to have_content(I18n.t("js.discourse_apim.status.suspended"))
    customer_window.close
    expect(page).to have_current_path("/apim")

    # and again, now that they're already there
    user_menu.open
    dashboard.open_notification("<b>Clinic</b>")
    expect(customer_window).to have_content("<b>Clinic</b>")
  end

  it "warns the team about a key somebody's posted until it's replaced" do
    key("free-clinic").alerts.create!(
      kind: "leaked",
      period: "today",
      details: {
        "at" => 1.hour.ago.iso8601,
        "seen" => true,
      },
    )
    sign_in(analyst)

    dashboard.open_key(key("free-clinic"))
    expect(customer_window).to have_content("It hasn't been replaced yet.")
    expect(customer_window).to have_chart
  end

  it "fetches everything from Azure the first time" do
    Jobs.run_immediately!
    DiscourseApim::Sync.start_afresh
    DiscourseApim::Key.delete_all
    sign_in(admin)

    dashboard.open.fetch_everything
    expect(dashboard).to have_customers("it@northshire.example", "clinic@example.com")
  end

  it "shows figures from Azure's reports when it can't read the logs" do
    DiscourseApim::Sync.start_afresh
    DiscourseApim::Usage.delete_all
    hide_logs("Turn on the logs.")
    DiscourseApim::Sync.run
    sign_in(admin)

    dashboard.open
    expect(dashboard).to have_explanation("15 March 2027. Turn on the logs.")
    expect(dashboard).to have_no_error
    expect(dashboard).to have_customer("it@northshire.example", "900")
    expect(dashboard).to have_customer_needing_attention("clinic@example.com")
  end

  it "shows customers without figures when it can't get any" do
    DiscourseApim::Sync.start_afresh
    hide_logs("Turn on the logs")
    azure.stubs(:reported_history).raises(DiscourseApim::AzureApim::Error.new("Retired"))
    DiscourseApim::Sync.run
    sign_in(admin)

    dashboard.open
    expect(dashboard).to have_error("Turn on the logs")
    expect(dashboard).to have_customers("it@northshire.example", "clinic@example.com")
    expect(dashboard).to have_no_figures

    dashboard.open_customer("clinic@example.com")
    expect(customer_window).to have_no_usage
  end

  it "shows new figures as soon as they arrive" do
    sign_in(admin)
    dashboard.open
    expect(dashboard).to have_customer("it@northshire.example", "900")

    azure.record("paid-northshire", 1.minute.ago, success: 42)
    DiscourseApim::Sync.run
    expect(dashboard).to have_customer("it@northshire.example", "942")
  end

  it "describes each plan's limits" do
    azure.add_product("trial", approval: true, quota: [1000, 0], rate: [5, 60])
    DiscourseApim::Sync.new.catalogue
    DiscourseApim::Plan.find_by!(azure_id: "paid").update!(guide_calls_per_month: 2000)
    sign_in(analyst)

    dashboard.open
    expect(dashboard).to have_plan("Free", "Up to 250 calls every 30 days")
    expect(dashboard).to have_plan("Paid", "About 2,000 calls a month")
    expect(dashboard).to have_plan("Trial", "Up to 1,000 calls in total")
    expect(dashboard).to have_plan("Trial", "Up to 5 calls a minute")
  end

  it "lets each person choose how often they get the team's summary" do
    SiteSetting.discourse_apim_reports_enabled = true
    sign_in(analyst)
    dashboard.open
    expect(report_choice).to have_choice("never")
    report_choice.choose("weekly")
    expect(report_choice).to have_saved

    dashboard.open
    expect(report_choice).to have_choice("weekly")
  end

  it "lets admins record what everyone on a plan has agreed to" do
    sign_in(admin)
    dashboard.open.edit_plan("Paid")
    plan_window.choose_agreed("Paying")

    expect(dashboard).to have_plan("Paid", "Paying")
    dashboard.choose_agreed("Paying")
    expect(dashboard).to have_customers("it@northshire.example")
  end

  it "lets admins say who a key belongs to and set a guide limit" do
    sign_in(admin)
    dashboard.open.open_customer("it@northshire.example")
    customer_window.choose_owner("hospital")
    customer_window.fill_in(guide_calls_per_month: "1000")
    customer_window.save

    expect(customer_window).to have_saved
    expect(dashboard).to have_customer("Northshire Hospital", "90% of 1,000 guide")
  end
end
