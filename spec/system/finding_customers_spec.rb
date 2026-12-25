# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe "Finding customers" do
  fab!(:analyst, :user)
  fab!(:team) { Fabricate(:group, users: [analyst]) }

  let(:azure) { FakeAzure.new }
  let(:dashboard) { PageObjects::Pages::ApimDashboard.new }

  before do
    SiteSetting.discourse_apim_dashboard_groups = team.id.to_s
    set_up_apim
    azure.add_api("tides", path: "tides/v1")
    azure.add_account("clinic", email: "it@clinic.example")
    azure.add_account("council", email: "it@council.example", product: "paid")
    azure.add_account("school", email: "it@school.example", product: "paid")
    azure.record("free-clinic", 1.day.ago, success: 200)
    azure.record("paid-council", 1.day.ago, success: 900)
    azure.record("paid-school", 1.day.ago, success: 100)
    sync
    sign_in(analyst)
  end

  def add_api_to_plan(api, plan)
    plan = DiscourseApim::Plan.find_by!(azure_id: plan)
    plan.update!(api_ids: [*plan.api_ids, api])
  end

  it "narrows them down by API and how many calls they make" do
    add_api_to_plan("tides", "paid")

    dashboard.open.choose_api("Tides API")
    expect(dashboard).to have_customers("it@council.example", "it@school.example")

    dashboard.choose_calls(from: 500)
    expect(dashboard).to have_customers("it@council.example")

    dashboard.choose_calls(from: 500, to: 600)
    expect(dashboard).to have_no_customers

    dashboard.reset_filters
    expect(dashboard).to have_customers(
      "it@council.example",
      "it@clinic.example",
      "it@school.example",
    )

    dashboard.choose_calls(from: 150, to: 500)
    expect(dashboard).to have_customers("it@clinic.example")
  end

  it "doesn't ask which API if they can all only use the same one" do
    dashboard.open
    expect(dashboard).to have_customer("it@council.example")
    expect(dashboard).to have_no_choice_of_api
  end

  it "keeps the same ones when the page is bookmarked or shared" do
    dashboard.open.choose_plan("Paid").choose_calls(to: 500).filter_by("no_purpose")
    expect(dashboard).to have_customers("it@school.example")
    expect(dashboard).to have_filters_in_address("plan", "max_calls", "show")

    dashboard.open_shared_filters
    expect(dashboard).to have_customers("it@school.example")
    dashboard.search_for("council")
    expect(dashboard).to have_no_customers
  end

  it "says whose key it is when one is pasted in, keeping it out of the page's address" do
    DiscourseApim::Fingerprints.new.update

    dashboard.open.choose_plan("Free").search_for(azure.secret("paid-council"))
    expect(dashboard).to have_answer("This key belongs to it@council.example, and it works.")
    expect(dashboard).to have_customers("it@council.example")
    expect(dashboard).to have_filters_in_address("plan")

    dashboard.search_for("clinic")
    expect(dashboard).to have_no_answer
    expect(dashboard).to have_customers("it@clinic.example")
  end

  it "checks every key with Azure before saying that one isn't anybody's" do
    dashboard.open.search_for(azure.secret("paid-school"))
    expect(dashboard).to have_answer("so we're checking all 3 with Azure")

    Jobs::DiscourseApim::CheckKeys.new.execute({})
    expect(dashboard).to have_answer("This key belongs to it@school.example")
    expect(dashboard).to have_customers("it@school.example")

    dashboard.search_for("b" * 32)
    expect(dashboard).to have_answer("This isn't one of your service's keys.")
  end

  it "says if it can't check them with Azure" do
    dashboard.open.search_for("b" * 32)
    expect(dashboard).to have_answer("so we're checking all 3 with Azure")

    azure.stubs(:show_api_keys).raises(DiscourseApim::AzureApim::Error.new("Azure is down"))
    Jobs::DiscourseApim::CheckKeys.new.execute({})
    expect(dashboard).to have_answer("We couldn't check them all with Azure")
  end

  it "downloads only the ones that are listed" do
    dashboard.open
    expect(dashboard).to have_download_of_everyone

    dashboard.search_for("council")
    expect(dashboard).to have_download_of(key("paid-council"))
  end
end
