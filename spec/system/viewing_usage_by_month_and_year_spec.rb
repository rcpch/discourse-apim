# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe "Viewing usage by month and year" do
  fab!(:analyst, :user)
  fab!(:customer) { Fabricate(:user, username: "jane", email: "it@clinic.example") }
  fab!(:team) { Fabricate(:group, users: [analyst]) }

  let(:azure) { FakeAzure.new }
  let(:usage_page) { PageObjects::Pages::ApimUsage.new }
  let(:keys_page) { PageObjects::Pages::ApimKeys.new }
  let(:this_month) { Time.now.utc.beginning_of_month }
  let(:last_month) { this_month.prev_month }

  before do
    # So that last month is always in the same year
    SiteSetting.discourse_apim_year_start_month = 6.months.ago.month
    SiteSetting.discourse_apim_dashboard_groups = team.id.to_s
    set_up_apim
    azure.first_logged_call = 2.years.ago
    azure.add_account("clinic", email: "it@clinic.example")
    azure.add_account("council", email: "it@council.example", product: "paid")
    sync
    add_month("free-clinic", last_month.prev_year, 40)
    add_month("free-clinic", last_month, 50)
    add_month("free-clinic", this_month, 30)
    add_month("paid-council", last_month, 1000)
    key("paid-council").update!(guide_calls_per_month: 500)
  end

  def add_month(sid, month, calls)
    add_usage(key(sid), month, hourly: false, success: calls)
  end

  def name_of(month)
    month.strftime("%B %Y")
  end

  it "shows the team what every organisation used, in a year or a month" do
    year, year_before = DiscourseApim::UsagePeriod.years.map(&:name)
    sign_in(analyst)

    usage_page.open_from_dashboard
    expect(usage_page).to have_heading("Usage in #{year}")
    expect(usage_page).to have_figure("Successful calls", "1,080", "up 2,600% on a year earlier")
    expect(usage_page).to have_figure("Organisations", "2", "1 a year earlier")
    expect(usage_page).to have_month(name_of(last_month), calls: "1,050", organisations: 2)
    expect(usage_page).to have_organisation("council.example", "Not known.*1,000")

    usage_page.open_month(name_of(last_month))
    expect(usage_page).to have_heading("Usage in #{name_of(last_month)}")
    expect(usage_page).to have_focused_heading
    expect(usage_page).to have_figure("Successful calls", "1,050")
    expect(usage_page).to have_no_months

    usage_page.choose_month(name_of(this_month))
    expect(usage_page).to have_heading("Usage in #{name_of(this_month)} so far")
    expect(usage_page).to have_no_organisation("council.example")

    usage_page.choose_year(year_before)
    expect(usage_page).to have_heading("Usage in #{year_before}")
    expect(usage_page).to have_organisation("clinic.example", "40")

    usage_page.choose_year(year)
    expect(usage_page).to have_heading("Usage in #{year}")
    expect(page).to have_current_path("/apim/usage")
  end

  it "lets the team search and filter, and open a customer" do
    sign_in(analyst)
    usage_page.open_from_dashboard

    usage_page.filter_by("free")
    expect(usage_page).to have_organisation("clinic.example")
    expect(usage_page).to have_no_organisation("council.example")

    usage_page.filter_by("started")
    expect(usage_page).to have_organisation("council.example", "First call on")
    expect(usage_page).to have_no_organisation("clinic.example")

    usage_page.filter_by("above_guide")
    expect(usage_page).to have_organisation("council.example", "500")
    expect(usage_page).to have_no_organisation("clinic.example")

    usage_page.filter_by("all").search_for("CLINIC")
    expect(usage_page).to have_no_organisation("council.example")

    usage_page.open_organisation("clinic.example")
    expect(PageObjects::Modals::Base.new).to have_content("it@clinic.example")
  end

  it "shows customers what they've used" do
    key("free-clinic").update!(user: customer)
    sign_in(customer)

    keys_page.visit_for(customer).open_years
    expect(keys_page).to have_calls_by_year(last_month.strftime("%B"), 50, 40)
    expect(keys_page).to have_calls_by_year(this_month.strftime("%B"), "30 so far", 0)
    expect(keys_page).to have_calls_by_year("Total", 80, 40)
  end
end
