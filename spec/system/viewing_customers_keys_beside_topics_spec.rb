# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe "Viewing customers' keys beside topics" do
  fab!(:admin) { Fabricate(:admin, email: "sam@team.example") }
  fab!(:jane) { Fabricate(:user, name: "Jane Smith", email: "jane@clinic.example") }
  fab!(:topic) { Fabricate(:post, user: jane).topic }

  let(:azure) { FakeAzure.new }
  let(:topic_page) { PageObjects::Pages::Topic.new }
  let(:summary) { PageObjects::Components::ApimCustomerSummary.new }
  let(:card_summary) { PageObjects::Components::ApimCustomerSummary.new(".user-card") }
  let(:customer_window) { PageObjects::Modals::Base.new }

  before do
    set_up_apim
    azure.add_account("clinic", email: "it@clinic.example")
    azure.record("free-clinic", 1.hour.ago, success: 200)
    sync
  end

  it "shows your team the keys of whoever started a topic" do
    key("free-clinic").update!(user: jane, organisation: "Northshire Clinic")
    sign_in(admin)
    topic_page.visit_topic(topic)

    expect(summary).to have_heading("Their API key")
    expect(summary).to have_customer_key(
      "Jane Smith",
      "Northshire Clinic, Free",
      "Close to its limit",
      "200 calls in 30 days, 0% rejected.",
      "80% of its 250 limit used.",
    )

    summary.open_key("Jane Smith")
    expect(customer_window).to be_open
    expect(customer_window).to have_content("it@clinic.example")
  end

  it "suggests keys that nobody's been given, and lets your team say whose they are" do
    sign_in(admin)
    topic_page.visit_topic(topic)
    expect(summary).to have_heading("This could be their API key")
    expect(summary).to have_note("If it's theirs, open it and choose an owner.")

    summary.open_key("it@clinic.example")
    owner = PageObjects::Components::SelectKit.new(".apim-customer-modal .email-group-user-chooser")
    owner.expand
    owner.search(jane.username)
    owner.select_row_by_value(jane.username)
    customer_window.click_primary_button
    expect(customer_window).to have_content("Saved")

    customer_window.close
    expect(summary).to have_heading("Their API key")
    expect(summary).to have_customer_key("Jane Smith")
  end

  it "shows your team someone's keys on their user card" do
    key("free-clinic").update!(user: jane)
    sign_in(admin)
    topic_page.visit_topic(topic)
    find("#post_1 .main-avatar").click

    expect(card_summary).to have_customer_key("Jane Smith", "Close to its limit")
    card_summary.open_key("Jane Smith")
    expect(customer_window).to be_open
  end

  it "doesn't show customers anything" do
    key("free-clinic").update!(user: jane)
    sign_in(jane)
    topic_page.visit_topic(topic)

    expect(topic_page).to have_topic_title(topic.title)
    expect(summary).to have_no_summary
  end
end
