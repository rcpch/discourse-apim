# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe "Asking for a different plan" do
  fab!(:admin) { Fabricate(:admin, email: "sam@team.example") }
  fab!(:ann) { Fabricate(:user, name: "Ann Lee", email: "ann@clinic.example") }

  let(:azure) { FakeAzure.new }
  let(:keys_page) { PageObjects::Pages::ApimKeys.new }
  let(:dashboard) { PageObjects::Pages::ApimDashboard.new }
  let(:plan_window) { PageObjects::Modals::ApimPlan.new }
  let(:customer_window) { PageObjects::Modals::ApimCustomer.new }
  let(:review_page) { PageObjects::Pages::ApimPlanReview.new }
  let(:decline_window) { PageObjects::Modals::ApimDeclinePlan.new }
  let(:messages) { PageObjects::Pages::UserPrivateMessages.new }
  let(:topic_list) { PageObjects::Components::TopicList.new }
  let(:message) { PageObjects::Pages::Topic.new }

  before do
    Jobs.run_immediately!
    set_up_apim
    azure.add_account("clinic", email: ann.email)
    sync
  end

  def read_message(title)
    messages.visit(ann)
    topic_list.visit_topic_with_title(title)
  end

  it "lets your team choose which plans customers can ask for, and move their keys" do
    sign_in(ann)
    keys_page.visit_for(ann)
    expect(keys_page).to have_key_for("Free")
    expect(keys_page).to have_no_other_plans

    sign_in(admin)
    dashboard.open.edit_plan("Paid")
    plan_window.let_customers_ask
    expect(dashboard).to have_plan("Paid", "Customers can ask to move to it")

    sign_in(ann)
    keys_page.visit_for(ann).ask_for_plan("paid", reason: "We're opening two more clinics")
    expect(keys_page).to have_plan_request("You asked to move this key to Paid")

    sign_in(admin)
    dashboard.open.open_customer("Ann Lee")
    customer_window.answer_plan_request
    expect(review_page).to have_details("Ann Lee", "We're opening two more clinics")
    review_page.approve
    expect(review_page).to have_status("Approved")

    sign_in(ann)
    read_message("Your API key has moved to Paid")
    expect(message).to have_post_content(post_number: 1, content: "from Free to Paid")
    keys_page.visit_for(ann)
    expect(keys_page).to have_key_for("Paid")
  end

  it "lets your team turn someone down, who's told why and can ask again" do
    plan_request = ask_for_plan(key("free-clinic"), by: ann)
    sign_in(admin)
    review_page.visit_reviewable(plan_request).turn_down
    decline_window.turn_down("Your contract runs until March.")
    expect(review_page).to have_status("Rejected")
    expect(review_page).to have_note("Your contract runs until March.")

    sign_in(ann)
    read_message("Your request to move your API key to Paid")
    expect(message).to have_post_content(post_number: 1, content: "Your contract runs until March.")
    keys_page.visit_for(ann)
    expect(keys_page).to have_key_for("Free")
    expect(keys_page).to have_other_plans
  end

  it "lets customers change their mind" do
    ask_for_plan(key("free-clinic"), by: ann)
    sign_in(ann)
    keys_page.visit_for(ann).withdraw_plan_request

    expect(keys_page).to have_other_plans
  end
end
