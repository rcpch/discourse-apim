# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe "API dashboard" do
  fab!(:admin)
  fab!(:analyst, :user)
  fab!(:team) { Fabricate(:group).tap { |g| g.add(analyst) } }
  fab!(:hospital) { Fabricate(:group, name: "hospital", full_name: "Northshire Hospital") }

  let(:azure) { FakeAzure.new }
  let(:modal) { PageObjects::Modals::Base.new }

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

  it "fetches everything from Azure the first time" do
    Jobs.run_immediately!
    DiscourseApim::Sync.start_afresh
    DiscourseApim::Key.delete_all
    sign_in(admin)

    visit("/apim")
    find(".empty-state__cta .btn").click
    expect(page).to have_css(".--customers tbody tr", count: 2)
  end

  it "shows customers without figures when it can't read the logs" do
    DiscourseApim::Sync.start_afresh
    azure.stubs(:first_logged_call).raises(AzureAPIMError.new("Turn on the logs"))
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
