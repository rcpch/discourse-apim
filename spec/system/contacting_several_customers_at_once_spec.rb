# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe "Contacting several customers at once" do
  fab!(:admin) { Fabricate(:admin, username: "sam", email: "sam@team.example") }
  fab!(:analyst) { Fabricate(:user, email: "alex@team.example") }
  fab!(:analysts) { Fabricate(:group, users: [analyst]) }
  fab!(:jane) { Fabricate(:user, username: "jane", name: "Jane Smith", email: "it@clinic.example") }
  fab!(:raj) { Fabricate(:user, username: "raj", name: "Raj Patel", email: "it@council.example") }

  let(:azure) { FakeAzure.new }
  let(:dashboard) { PageObjects::Pages::ApimDashboard.new }
  let(:contact_window) { PageObjects::Modals::ApimContactCustomers.new }
  let(:customer_window) { PageObjects::Modals::ApimCustomer.new }
  let(:dialog) { PageObjects::Components::Dialog.new }
  let(:topic_page) { PageObjects::Pages::Topic.new }
  let(:cdp) { PageObjects::CDP.new }

  before do
    Jobs.run_immediately!
    set_up_apim
    SiteSetting.discourse_apim_dashboard_groups = analysts.id.to_s
    azure.add_account("clinic", email: jane.email)
    azure.add_account("council", email: raj.email, product: "paid")
    azure.add_account("school", email: "it@school.example")
    azure.add_account("surgery", email: "it@surgery.example")
    azure.add_account("museum", email: "placeholder@team.example")
    sync
  end

  it "lets staff message everyone who's joined, and gives them addresses for the rest" do
    sign_in(admin)
    dashboard.open.contact_customers
    expect(contact_window.people).to have_only("Jane Smith" => "@jane, Free", "Raj Patel" => "Paid")
    expect(contact_window).to have_content("1 customer can't be reached")

    contact_window.people.leave_out("Raj Patel")
    contact_window.write(title: "Maintenance " * 30, message: "The API will be off for an hour.")
    contact_window.send_messages
    expect(contact_window).to have_problem("Title is too long")

    contact_window.write(title: "Planned maintenance").send_messages
    expect(contact_window).to have_notice("Your message is on its way.")

    cdp.allow_clipboard
    contact_window.copy_addresses
    expect(contact_window).to have_content("Copied")
    cdp.clipboard_has_text?("it@school.example; it@surgery.example")
    contact_window.close

    dashboard.open_customer("Raj Patel")
    expect(customer_window).to have_no_notes
    customer_window.close

    dashboard.open_customer("Jane Smith")
    expect(customer_window).to have_note("Planned maintenance", "Message from sam")
    customer_window.open_message("Planned maintenance")
    expect(topic_page).to have_post_content(
      post_number: 1,
      content: "The API will be off for an hour.",
    )
  end

  it "asks before throwing away a message that somebody's writing" do
    sign_in(admin)
    dashboard.open.contact_customers
    contact_window.write(title: "Planned maintenance").close
    expect(dialog).to have_content("Do you want to discard your message?")

    dialog.click_no
    expect(contact_window).to have_written_title("Planned maintenance")

    contact_window.close
    dialog.click_yes
    expect(contact_window).to be_closed
  end

  it "gives people who can't message customers everyone's address instead" do
    sign_in(analyst)
    dashboard.open.contact_customers
    expect(contact_window).to have_no_way_to_message

    contact_window.show_addresses
    expect(contact_window).to have_content("it@clinic.example")
    expect(contact_window).to have_content("it@school.example")
  end
end
