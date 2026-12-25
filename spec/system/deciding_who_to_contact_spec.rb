# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe "Deciding who to contact" do
  fab!(:admin)
  fab!(:analyst) { Fabricate(:user, username: "analyst", refresh_auto_groups: true) }
  fab!(:jane) { Fabricate(:user, name: "Jane Smith", email: "jane@clinic.example") }
  fab!(:team) { Fabricate(:group, users: [analyst]) }

  let(:azure) { FakeAzure.new }
  let(:contact_list) { PageObjects::Pages::ApimFollowUp.new }
  let(:dashboard) { PageObjects::Pages::ApimDashboard.new }
  let(:customer_window) { PageObjects::Modals::ApimCustomer.new }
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

  it "shows the team who to talk to, and lets them say when they have" do
    sign_in(analyst)
    contact_list.open_from_dashboard

    expect(contact_list).to have_count_in_tab(2)
    expect(contact_list).to have_customer_to_contact(
      "Jane Smith",
      "blocked",
      "80 calls were blocked",
    )
    expect(contact_list).to have_customer_to_contact("it@council.example", "over_guide", "2,500")
    expect(dashboard).to have_link_in_sidebar
    # What's been agreed isn't up to them
    expect(contact_list).to have_no_way_to_record_agreements

    contact_list.add_note("Jane Smith", "Rang Jane\nBack on Monday", hide_for: "For a month")
    expect(contact_list).to have_focused_heading
    expect(contact_list).to have_count_in_tab(1)
    expect(contact_list).to have_no_customer_to_contact("Jane Smith", "blocked")
    expect(contact_list).to have_customer("Jane Smith", "Rang Jane")

    contact_list.put_back("Jane Smith")
    expect(contact_list).to have_customer_to_contact("Jane Smith", "blocked")
    expect(contact_list).to have_focused_customer("Jane Smith")
  end

  it "starts a message or an email for them to finish" do
    sign_in(admin)
    contact_list.open
    expect(contact_list.email_link("it@council.example")).to start_with(
      "mailto:it@council.example?subject=Your%20API%20usage&body=Hello%2C%0D%0A%0D%0AYou%20made",
    )
    expect(contact_list).to have_no_way_to_message("it@council.example")

    contact_list.start_message("Jane Smith")
    expect(composer).to have_input_title("Your API key reached its limit")
    expect(composer.composer_input.value).to include("80 of your calls to our API were blocked")
    expect(composer).to have_content(jane.username)
  end

  it "saves what's been agreed as it's chosen, and keeps everyone where they are" do
    sign_in(admin)
    contact_list.open
    expect(contact_list).to have_figure("Not known", "5,400", "2 keys")

    contact_list.record_agreed("it@app.example", "Our own")
    expect(contact_list).to have_saved_agreement("it@app.example")
    expect(contact_list).to have_figure("Our own", "2,900", "1 key")

    contact_list.choose_agreed("it@council.example", "Our own")
    expect(contact_list).to have_count_in_tab(1)
    expect(contact_list).to have_customer_to_contact("it@council.example", "over_guide")

    contact_list.open
    expect(contact_list).to have_customer_to_contact("Jane Smith", "blocked")
    expect(contact_list).to have_no_customer("it@app.example")
    expect(contact_list).to have_no_customer("it@council.example")
  end

  it "opens everything else about a customer" do
    sign_in(admin)
    contact_list.open.open_customer("it@council.example")
    customer_window.fill_in(contact: "accounts@council.example", organisation: "Eastvale Council")
    customer_window.save
    expect(customer_window).to have_saved

    customer_window.add_note("They're ringing back")
    expect(customer_window).to have_note("They're ringing back", admin.username)
    expect(customer_window).to have_focused_way_to_add_note
    customer_window.close

    expect(contact_list).to have_customer("it@council.example", "Eastvale Council, Paid")
    expect(contact_list).to have_customer("it@council.example", "They're ringing back")
    expect(contact_list).to have_email("it@council.example", "accounts@council.example")
    expect(contact_list).to have_focused_customer("it@council.example")
  end

  it "asks for an address if the only one in Azure is the team's own" do
    SiteSetting.contact_email = "api@council.example"
    sign_in(admin)
    contact_list.open
    expect(contact_list).to have_no_email("it@council.example")

    contact_list.add_contact("it@council.example")
    customer_window.fill_in(contact: "accounts@council.example")
    customer_window.save
    expect(customer_window).to have_saved
    customer_window.close

    expect(contact_list).to have_email("it@council.example", "accounts@council.example")
    expect(contact_list).to have_focused_customer("it@council.example")
  end
end
