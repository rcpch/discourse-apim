# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe "Turning off unused keys" do
  fab!(:admin) { Fabricate(:admin, email: "sam@team.example") }
  fab!(:ann) { Fabricate(:user, name: "Ann Lee", username: "ann", email: "ann@clinic.example") }

  let(:azure) { FakeAzure.new }
  let(:dashboard) { PageObjects::Pages::ApimDashboard.new }
  let(:ask_window) { PageObjects::Modals::ApimAskIfNeeded.new }
  let(:retire_window) { PageObjects::Modals::ApimRetireKeys.new }
  let(:customer_window) { PageObjects::Modals::ApimCustomer.new }
  let(:keys_page) { PageObjects::Pages::ApimKeys.new }
  let(:emailed_page) { PageObjects::Pages::ApimUnusedKeys.new }
  let(:toasts) { PageObjects::Components::Toasts.new }

  before do
    Jobs.run_immediately!
    set_up_apim
    azure.add_account("clinic", email: ann.email)
    azure.add_account("council", email: "it@council.example")
    azure.add_account("school", email: "it@school.example")
    azure.record("free-school", 1.hour.ago, success: 5)
    sync
  end

  it "asks everyone who isn't using theirs, and turns one off if it isn't needed" do
    sign_in(admin)
    dashboard.open
    expect(dashboard).to have_no_way_to_ask_if_needed

    dashboard.filter_by("never_used").ask_if_needed
    expect(ask_window.people).to have_only("@ann" => "Free", "it@council.example" => "Free")
    ask_window.write_message("We're tidying up.").send_messages(2)
    expect(toasts).to have_success("2 messages are on their way")
    expect(dashboard).to have_no_way_to_ask_if_needed
    dashboard.filter_by("asked_if_needed")
    expect(dashboard).to have_customers("Ann Lee", "it@council.example")

    sign_in(ann)
    keys_page.visit_for(ann)
    expect(keys_page).to have_question("Do you still need this key?")
    keys_page.turn_off_key
    expect(toasts).to have_success("Your key is off now.")
    expect(keys_page).to have_question("This key was turned off")

    keys_page.turn_key_back_on
    expect(toasts).to have_success("Your key is working again.")
    expect(keys_page).to have_no_question
  end

  it "lets customers without an account answer from the email" do
    sign_in(admin)
    dashboard.open.open_customer("it@council.example")
    customer_window.ask_if_needed("We're tidying up.")
    expect(customer_window).to have_idle_key("to answer")

    using_session("customer") do
      emailed_page.open_from(ActionMailer::Base.deliveries.last)
      expect(emailed_page).to have_key("Free, for Growth API", "Do you still need this key?")

      emailed_page.turn_off("Free")
      expect(emailed_page).to have_key("Free, for Growth API", "This key is off")

      emailed_page.turn_back_on("Free")
      expect(emailed_page).to have_key("Free, for Growth API", "This key is staying on")
    end

    dashboard.open.open_customer("it@council.example")
    expect(customer_window).to have_idle_key("that this key is still needed")
  end

  it "only lets a group's owners answer for it" do
    owner = Fabricate(:user)
    clinic = Fabricate(:group, users: [ann])
    clinic.add_owner(owner)
    key("free-clinic").update!(user: nil, group: clinic)
    ask_if_needed(key("free-clinic"), by: admin)

    sign_in(ann)
    keys_page.visit_for_group(clinic)
    expect(keys_page).to have_question("Only an owner of this group can answer.")
    expect(keys_page).to have_no_way_to_answer

    sign_in(owner)
    keys_page.visit_for_group(clinic).keep_key
    expect(toasts).to have_success("We won't ask about this key again for a year.")
    expect(keys_page).to have_no_question
  end

  context "when nobody's answered in time" do
    before do
      due_on = 1.day.ago
      ask_if_needed(key("free-clinic"), by: admin, due_on:)
      ask_if_needed(key("free-council"), by: admin, due_on:, email: "it@council.example")
      sign_in(admin)
      dashboard.open.filter_by("unanswered")
    end

    it "lets your team answer for a customer" do
      dashboard.open_customer("Ann Lee")
      expect(customer_window).to have_idle_key("They hadn't answered by")

      customer_window.say_still_needed
      expect(customer_window).to have_idle_key("that this key is still needed")
      customer_window.close
      expect(dashboard).to have_customers("it@council.example")
    end

    it "lets your team turn them all off, apart from any they leave out" do
      dashboard.turn_off_keys
      expect(retire_window.people).to have_only("Ann Lee" => "Free", "it@council.example" => "Free")

      retire_window.people.leave_out("Ann Lee")
      retire_window.turn_off_keys(1)
      expect(toasts).to have_success("The key is being turned off")
      expect(dashboard).to have_customers("Ann Lee")
      dashboard.filter_by("suspended")
      expect(dashboard).to have_customers("it@council.example")
    end
  end
end
