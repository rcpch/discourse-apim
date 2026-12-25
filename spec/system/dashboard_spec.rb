# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe "API dashboard" do
  fab!(:admin)
  fab!(:analyst, :user)
  fab!(:team) { Fabricate(:group).tap { |g| g.add(analyst) } }
  fab!(:hospital) { Fabricate(:group, name: "hospital", full_name: "Northshire Hospital") }

  let(:azure) { FakeAzure.new }
  let(:modal) { PageObjects::Modals::Base.new }
  let(:dashboard) { PageObjects::Pages::ApimDashboard.new }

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
    visit("/")
    click_link(I18n.t("js.discourse_apim.dashboard.title"))

    expect(page).to have_css(".apim-attention li", count: 1, text: "clinic@example.com")
    expect(page).to have_css(".--customers tbody tr", count: 2)

    find(".filter-input").fill_in(with: "northshire")
    expect(page).to have_css(".--customers tbody tr", count: 1, text: "900")

    find(".--customers .apim-link").click
    expect(modal).to be_open
    expect(page).to have_css(".apim-customer-modal .apim-chart canvas")
    expect(page).to have_no_css(".apim-customer-modal form")
    expect(page).to have_no_css(".apim-plan-table .btn")
  end

  it "takes the team from a notification to the customer it's about" do
    SiteSetting.discourse_apim_team_group = team.id
    azure.subscriptions["paid-northshire"]["properties"]["state"] = "suspended"
    azure.subscriptions["free-clinic"]["properties"]["displayName"] = "<b>Clinic</b>"
    azure.subscriptions["free-clinic"]["properties"]["scope"] = "/products/paid"
    sync
    sign_in(analyst)
    notice = ->(text) { find(".user-menu .discourse-apim-alert a", text: text) }

    visit("/")
    find(".current-user").click
    expect(notice.call("<b>Clinic</b>")).to have_content("Moved from Free to Paid in Azure")
    notice.call("it@northshire.example").click
    expect(modal).to have_content("it@northshire.example")
    expect(modal).to have_content(I18n.t("js.discourse_apim.status.suspended"))

    modal.close
    expect(page).to have_current_path("/apim")

    # and again, now that they're already there
    find(".current-user").click
    notice.call("<b>Clinic</b>").click
    expect(modal).to have_content("<b>Clinic</b>")

    key("free-clinic").alerts.create!(
      kind: "leaked",
      period: "today",
      details: {
        "at" => 1.hour.ago.iso8601,
        "seen" => true,
      },
    )
    visit("/apim?key=#{key("free-clinic").id}")
    expect(modal).to have_content("<b>Clinic</b>")
    expect(modal).to have_content("It hasn't been replaced yet.")
    expect(page).to have_css(".apim-customer-modal .apim-chart canvas")
  end

  it "fetches everything from Azure the first time" do
    Jobs.run_immediately!
    DiscourseApim::Sync.start_afresh
    DiscourseApim::Key.delete_all
    sign_in(admin)

    visit("/apim")
    find(".empty-state__cta .btn").click
    expect(page).to have_css(".--customers tbody tr", count: 2)
  end

  it "shows figures from Azure's reports when it can't read the logs" do
    DiscourseApim::Sync.start_afresh
    DiscourseApim::Usage.delete_all
    hide_logs("Turn on the logs.")
    DiscourseApim::Sync.run
    sign_in(admin)

    visit("/apim")
    expect(page).to have_css(".apim-note", text: "15 March 2027. Turn on the logs.")
    expect(page).to have_no_css(".alert-error")
    expect(page).to have_css(".--customers tbody tr", text: "900")
    expect(page).to have_css(".apim-attention li", count: 1, text: "clinic@example.com")
  end

  it "shows customers without figures when it can't get any" do
    DiscourseApim::Sync.start_afresh
    hide_logs("Turn on the logs")
    azure.stubs(:reported_history).raises(DiscourseApim::AzureApim::Error.new("Retired"))
    DiscourseApim::Sync.run
    sign_in(admin)

    visit("/apim")
    expect(page).to have_css(".alert-error", text: "Turn on the logs")
    expect(page).to have_css(".--customers tbody tr", count: 2)
    expect(page).to have_css(".--customers thead th", count: 2)
    expect(page).to have_no_css(".apim-figure, .apim-attention, .apim-chart")

    find("tr[data-key-id='#{key("free-clinic").id}'] .apim-link").click
    expect(modal).to have_content("clinic@example.com")
    expect(page).to have_no_css(".apim-customer-modal .apim-usage")
  end

  it "shows new figures as soon as they arrive" do
    sign_in(admin)
    visit("/apim")
    expect(page).to have_css(".--customers tbody tr", text: "900")

    azure.record("paid-northshire", 1.minute.ago, success: 42)
    DiscourseApim::Sync.run
    expect(page).to have_css(".--customers tbody tr", text: "942")
  end

  it "describes each plan's limits" do
    azure.add_product("trial", approval: true, quota: [1000, 0], rate: [5, 60])
    DiscourseApim::Sync.new.catalogue
    DiscourseApim::Plan.find_by!(azure_id: "paid").update!(guide_calls_per_month: 2000)
    sign_in(analyst)
    visit("/apim")

    row = ->(plan) { "tr[data-plan-id='#{DiscourseApim::Plan.find_by!(azure_id: plan).id}']" }
    expect(page).to have_css(row["free"], text: "Up to 250 calls every 30 days")
    expect(page).to have_css(row["paid"], text: "About 2,000 calls a month")
    expect(page).to have_css(row["trial"], text: "Up to 1,000 calls in total")
    expect(page).to have_css(row["trial"], text: "Up to 5 calls a minute")
  end

  it "lets each person choose how often they get the team's summary" do
    SiteSetting.discourse_apim_reports_enabled = true
    sign_in(analyst)
    visit("/apim")

    expect(page).to have_checked_field("apim-report-frequency", with: "never")
    choose("apim-report-frequency", option: "weekly")
    expect(page).to have_css(".apim-reports .apim-saved .d-icon")
    expect(DiscourseApim::Recipient.for_team(analyst).frequency).to eq("weekly")
  end

  it "lets admins record what everyone on a plan has agreed to" do
    sign_in(admin)
    visit("/apim")
    row = "tr[data-plan-id='#{DiscourseApim::Plan.find_by!(azure_id: "paid").id}']"
    find("#{row} .btn").click
    find("#apim-plan-agreed").select("Paying")
    find(".apim-plan-modal .btn-primary").click

    expect(page).to have_css(row, text: "Paying")
    dashboard.choose_agreed("Paying")
    expect(dashboard).to have_customers("it@northshire.example")
  end

  it "lets admins say who a key belongs to and set a guide limit" do
    sign_in(admin)
    visit("/apim")
    find("tr[data-key-id='#{key("paid-northshire").id}'] .apim-link").click

    owner = PageObjects::Components::SelectKit.new(".apim-customer-modal .email-group-user-chooser")
    owner.expand
    owner.search("hospital")
    owner.select_row_by_value("hospital")
    fill_in("apim-guide", with: "1000")
    find(".apim-customer-modal .d-modal__footer .btn-primary").click

    expect(modal).to have_content(I18n.t("js.discourse_apim.dashboard.details.saved"))
    expect(page).to have_css(".--customers tbody tr", text: "Northshire Hospital")
    expect(page).to have_css(".--customers tbody tr", text: "90% of 1,000 guide")
    expect(key("paid-northshire")).to have_attributes(group: hospital, guide_calls_per_month: 1000)
  end
end
