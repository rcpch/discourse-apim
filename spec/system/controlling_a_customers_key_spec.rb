# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe "Controlling a customer's key" do
  fab!(:admin) { Fabricate(:admin, email: "sam@team.example") }
  fab!(:ann) { Fabricate(:user, name: "Ann Lee", email: "ann@clinic.example") }

  let(:azure) { FakeAzure.new }
  let(:dashboard) { PageObjects::Pages::ApimDashboard.new }
  let(:customer_window) { PageObjects::Modals::ApimCustomer.new }
  let(:keys_page) { PageObjects::Pages::ApimKeys.new }
  let(:messages) { PageObjects::Pages::UserPrivateMessages.new }
  let(:topic_list) { PageObjects::Components::TopicList.new }
  let(:message) { PageObjects::Pages::Topic.new }

  before do
    Jobs.run_immediately!
    set_up_apim
    SiteSetting.discourse_apim_confirm_before_showing_keys = false
    azure.add_account("clinic", email: ann.email)
    sync
  end

  def open_customer
    dashboard.open.open_customer("Ann Lee")
  end

  def read_message(title)
    messages.visit(ann)
    topic_list.visit_topic_with_title(title)
  end

  it "lets your team suspend a key and turn it back on, and tells the customer why" do
    sign_in(admin)
    open_customer
    customer_window.suspend_key("The contract has ended.")
    expect(customer_window).to have_key_notice("suspended this key", "The contract has ended.")
    customer_window.close
    expect(dashboard).to have_customer("Ann Lee", "Suspended")

    sign_in(ann)
    read_message("Your API key has been suspended")
    expect(message).to have_post_content(post_number: 1, content: "The contract has ended.")
    keys_page.visit_for(ann)
    expect(keys_page).to have_notice("We turned this key off", "The contract has ended.")

    sign_in(admin)
    open_customer
    customer_window.turn_key_back_on
    expect(customer_window).to have_no_key_notice

    sign_in(ann)
    read_message("Your API key is working again")
    keys_page.visit_for(ann)
    expect(keys_page).to have_no_notice
  end

  it "asks a customer to replace their key by a date, until they have" do
    sign_in(admin)
    open_customer
    customer_window.ask_for_replacement("Old keys aren't safe.", by: 2.weeks.from_now.to_date)
    expect(customer_window).to have_key_notice("They haven't started yet.", "Old keys aren't safe.")
    customer_window.close
    dashboard.filter_by("asked_to_replace")
    expect(dashboard).to have_customer("Ann Lee", "Replace by")

    sign_in(ann)
    keys_page.visit_for(ann)
    expect(keys_page).to have_notice("Please replace this key by", "Old keys aren't safe.")
    keys_page.start_replacing_key

    sign_in(admin)
    open_customer
    expect(customer_window).to have_key_notice("They have the new key", "Old keys aren't safe.")

    sign_in(ann)
    keys_page.visit_for(ann).turn_off_old_key
    expect(keys_page).to have_no_notice

    sign_in(admin)
    open_customer
    expect(customer_window).to have_no_key_notice
  end

  it "keeps what your team have typed about the customer, until they save it" do
    sign_in(admin)
    open_customer
    customer_window.fill_in(organisation: "Eastvale Clinic")
    customer_window.suspend_key("The contract has ended.")
    expect(customer_window).to have_key_notice("suspended this key", "The contract has ended.")
    expect(customer_window).to have_details(organisation: "Eastvale Clinic")

    customer_window.save
    customer_window.close
    expect(dashboard).to have_customer("Eastvale Clinic", "Suspended")
  end

  it "lets your team change their mind about a replacement" do
    sign_in(admin)
    open_customer
    customer_window.ask_for_replacement("Old keys aren't safe.", by: 2.weeks.from_now.to_date)
    customer_window.withdraw_replacement_request
    expect(customer_window).to have_no_key_notice

    sign_in(ann)
    read_message("need to replace your API key")
    keys_page.visit_for(ann)
    expect(keys_page).to have_no_notice
  end

  it "lets your team replace a key straight away if it isn't safe" do
    sign_in(admin)
    open_customer
    customer_window.replace_key_now("It was on a public website.")
    expect(customer_window).to have_key_notice("replaced this key", "It was on a public website.")

    sign_in(ann)
    keys_page.visit_for(ann)
    expect(keys_page).to have_notice("We replaced this key", "It was on a public website.")
  end
end
