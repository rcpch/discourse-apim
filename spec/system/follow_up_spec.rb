# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe "Who to contact" do
  fab!(:admin)
  fab!(:analyst) { Fabricate(:user, username: "analyst", refresh_auto_groups: true) }
  fab!(:jane) { Fabricate(:user, name: "Jane Smith", email: "jane@clinic.example") }
  fab!(:team) { Fabricate(:group, users: [analyst]) }

  let(:azure) { FakeAzure.new }
  let(:modal) { PageObjects::Modals::Base.new }
  let(:composer) { PageObjects::Components::Composer.new }

  before do
    set_up_apim
    SiteSetting.navigation_menu = "sidebar"
    SiteSetting.discourse_apim_dashboard_groups = team.id.to_s
    azure.add_account("jane", email: jane.email)
    azure.add_account("council", email: "it@council.example", product: "paid")
    azure.add_account("app", email: "it@app.example", product: "by-hand", scope: "/")
    sync
    DiscourseApim::Plan.find_by!(azure_id: "paid").update!(guide_calls_per_month: 2000)
    add_calls("free-jane", 1..10, 25)
    add_blocked("free-jane", [1, 2], 40)
    add_calls("paid-council", 0, 2500)
    add_calls("by-hand-app", 1..70, 100)
  end

  def customer(sid)
    "[data-key-id='#{key(sid).id}']"
  end

  def in_group(kind, sid)
    "[data-kind='#{kind}'] #{customer(sid)}"
  end

  it "shows the team who to talk to, and lets them say when they have" do
    sign_in(analyst)
    visit("/apim")
    click_link("Who to contact (2)")

    expect(page).to have_css(in_group("blocked", "free-jane"), text: "80 calls were blocked")
    expect(page).to have_css(in_group("over_guide", "paid-council"), text: "2,500")
    expect(page).to have_css(".sidebar-section-link.active", text: "API dashboard")
    # What's been agreed isn't up to them
    expect(page).to have_no_css(".apim-agreement")

    within(customer("free-jane")) do
      find(".apim-add-note").click
      expect(page).to have_css("textarea:focus")
      fill_in("apim-note-#{key("free-jane").id}", with: "Rang Jane\nBack on Monday")
      find("select").select("For a month")
      find(".btn-primary").click
    end
    expect(page).to have_css("#apim-to-contact:focus")
    expect(page).to have_link("Who to contact (1)")
    expect(page).to have_no_css(in_group("blocked", "free-jane"))
    expect(page).to have_css(customer("free-jane"), text: "Rang Jane")

    find("#{customer("free-jane")} .btn", text: "Put back").click
    expect(page).to have_css("#{in_group("blocked", "free-jane")} .apim-link:focus")
  end

  it "starts a message or an email for them to finish" do
    sign_in(admin)
    visit("/apim/follow-up")

    expect(find("#{customer("paid-council")} .apim-email")[:href]).to start_with(
      "mailto:it@council.example?subject=Your%20API%20usage&body=Hello%2C%0D%0A%0D%0AYou%20made",
    )
    expect(page).to have_no_css("#{customer("paid-council")} .btn", text: "Message here")

    find("#{customer("free-jane")} .btn", text: "Message here").click
    expect(composer).to have_input_title("Your API key reached its limit")
    expect(composer.composer_input.value).to include("80 of your calls to our API were blocked")
    expect(page).to have_css("#reply-control", text: jane.username)
  end

  it "saves what's been agreed as it's chosen, and keeps everyone where they are" do
    sign_in(admin)
    visit("/apim/follow-up")
    expect(page).to have_css(".apim-figure", text: "Not known\n5,400\n2 keys")

    app = ".apim-who-pays #{customer("by-hand-app")}"
    find("#{app} select").select("Our own")
    expect(page).to have_css("#{app} .apim-saved .d-icon")
    expect(page).to have_css(".apim-figure", text: "Our own\n2,900\n1 key")
    expect(key("by-hand-app").arrangement).to eq("ours")

    council = in_group("over_guide", "paid-council")
    find("#{council} select").select("Our own")
    expect(page).to have_link("Who to contact (1)")
    expect(page).to have_css(council)

    visit("/apim/follow-up")
    expect(page).to have_css(in_group("blocked", "free-jane"))
    expect(page).to have_no_css("#{app}, #{council}")
  end

  it "opens everything else about a customer" do
    sign_in(admin)
    visit("/apim/follow-up")
    find("#{customer("paid-council")} .apim-link").click

    expect(modal).to have_content("it@council.example")
    fill_in("apim-contact", with: "accounts@council.example")
    fill_in("apim-organisation", with: "Eastvale Council")
    find(".apim-customer-modal .d-modal__footer .btn-primary").click
    expect(modal).to have_content(I18n.t("js.discourse_apim.dashboard.details.saved"))

    find(".apim-customer-modal .apim-add-note").click
    find(".apim-notes textarea").fill_in(with: "They're ringing back")
    find(".apim-notes .btn-primary").click
    expect(page).to have_css(".apim-notes li", text: "They're ringing back")
    expect(page).to have_css(".apim-notes .apim-add-note:focus")
    modal.close

    council = customer("paid-council")
    expect(page).to have_css("#{council} .apim-email", text: "accounts@council.example")
    expect(page).to have_css(council, text: "Eastvale Council, Paid")
    expect(page).to have_css(council, text: "They're ringing back")
    expect(page).to have_css("#{council} .apim-link:focus")
  end

  it "asks for an address if the only one in Azure is the team's own" do
    SiteSetting.contact_email = "api@council.example"
    sign_in(admin)
    visit("/apim/follow-up")

    council = customer("paid-council")
    expect(page).to have_no_css("#{council} .apim-email")
    find("#{council} .btn", text: I18n.t("js.discourse_apim.follow_up.add_contact")).click
    fill_in("apim-contact", with: "accounts@council.example")
    find(".apim-customer-modal .d-modal__footer .btn-primary").click
    expect(modal).to have_content(I18n.t("js.discourse_apim.dashboard.details.saved"))
    modal.close

    expect(page).to have_css("#{council} .apim-email", text: "accounts@council.example")
    expect(page).to have_css("#{council} .apim-link:focus")
  end
end
