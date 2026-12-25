# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe "Customer health" do
  fab!(:admin)
  fab!(:analyst, :user)
  fab!(:team) { Fabricate(:group, users: [analyst]) }

  let(:azure) { FakeAzure.new }
  let(:modal) { PageObjects::Modals::Base.new }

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

  def organisation(sid)
    ".apim-table.--health [data-key-id='#{key(sid).id}']"
  end

  it "shows the team how everyone's doing, on one page they can search" do
    sign_in(analyst)
    visit("/apim")
    click_link("Customer health")

    expect(page).to have_css(".sidebar-section-link.active", text: "API dashboard")
    expect(page).to have_css(".apim-figure", text: "Calls, last 12 months\n900\n3 organisations")
    expect(page).to have_css(".apim-figure", text: "Free\n100\n1 organisation")
    expect(page).to have_css("#{organisation("paid-council")} .--calls", text: "500")
    expect(page).to have_css("#{organisation("paid-council")} .--limit", text: "of 2,000 guide")
    expect(page).to have_css("#{organisation("free-clinic")} .--next", text: "Offer a bigger plan")
    expect(page).to have_css("#{organisation("free-clinic")} svg[role='img']")
    # That's for whoever manages the dashboard
    expect(page).to have_no_css(".apim-health__missing")

    find("[data-filter='free']").click
    expect(page).to have_css(".apim-table.--health tbody tr", count: 1)
    expect(page).to have_content("Showing 1 of 3 organisations.")

    find("[data-filter='all']").click
    find(".filter-input").fill_in(with: "TEST@app")
    expect(page).to have_css(".apim-table.--health tbody tr", count: 1, text: "app.example")
    find(".filter-input").fill_in(with: "nobody")
    expect(page).to have_content(I18n.t("js.discourse_apim.organisations.no_matches"))
  end

  it "keeps up with what's recorded about each key" do
    sign_in(admin)
    visit("/apim/customer-health")
    expect(page).to have_css(".apim-health__missing")

    find("#{organisation("paid-app")} .apim-link", text: "dev@app.example").click
    expect(modal).to have_content("dev@app.example")
    find("#apim-agreed").select("Paying")
    fill_in("apim-organisation", with: "Westford Apps")
    fill_in("apim-purpose", with: "An app for parents")
    find(".apim-customer-modal .d-modal__footer .btn-primary").click
    expect(modal).to have_content(I18n.t("js.discourse_apim.dashboard.details.saved"))
    modal.close

    app = organisation("paid-app")
    expect(page).to have_css("#{app} strong", text: "Westford Apps")
    expect(page).to have_css(app, text: "An app for parents")
    expect(page).to have_css("#{app} .--agreed", text: "Paying")
    expect(page).to have_css("#{app} .apim-link", count: 2)
    expect(page).to have_css("#{app} .apim-link:focus")
    expect(page).to have_css(".apim-figure", text: "Paying\n300\n1 organisation")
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
    visit("/apim/customer-health")

    within(organisation("paid-council")) do
      expect(page).to have_css(".apim-link", text: "Northshire Hospital")
      expect(page).to have_link("People in hospital", href: "/g/hospital", exact: true)
    end
    within(organisation("free-clinic")) do
      expect(page).to have_css(".apim-link", text: "Eastvale Clinic")
      expect(page).to have_link("@Jane", href: "/u/jane", exact: true)
    end
  end

  it "keeps people's place when they take one of their own systems off it" do
    sign_in(admin)
    visit("/apim/customer-health")

    council = organisation("paid-council")
    find("#{council} .apim-link").click
    find("#apim-agreed").select("Our own")
    find(".apim-customer-modal .d-modal__footer .btn-primary").click
    expect(modal).to have_content(I18n.t("js.discourse_apim.dashboard.details.saved"))
    modal.close

    expect(page).to have_no_css(council)
    expect(page).to have_css(
      "#{organisation("paid-app")} .apim-link:focus",
      text: "dev@app.example",
    )
  end
end
