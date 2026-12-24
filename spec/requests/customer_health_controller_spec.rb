# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::CustomerHealthController do
  let(:azure) { FakeAzure.new }

  fab!(:admin)
  fab!(:analyst, :user)
  fab!(:customer) { Fabricate(:user, email: "customer@example.org") }
  fab!(:team) { Fabricate(:group, users: [analyst]) }

  let(:pages) do
    %w[/apim/customer-health /apim/health-report.json /apim/health-report/organisations.csv]
  end

  before do
    set_up_apim
    SiteSetting.discourse_apim_dashboard_groups = team.id.to_s
    azure.add_account("customer", email: "customer@example.org")
    sync
    add_calls("free-customer", 1, 5)
  end

  it "is for people who can see the dashboard" do
    sign_in(analyst)
    pages.each do |page|
      get page
      expect(response.status).to eq(200)
    end
    get "/apim/health-report.json"
    expect(response.parsed_body).to include("can_manage" => false)
    expect(response.parsed_body["organisations"].sole).to include(
      "name" => "example.org",
      "calls" => 5,
    )

    sign_in(customer)
    pages.each do |page|
      get page
      expect(response.status).to eq(404)
    end

    sign_out
    get "/apim/health-report/organisations.csv"
    expect(response.status).to eq(404)
  end

  it "never includes a key" do
    sign_in(admin)
    pages.each do |page|
      get page
      %w[primary secondary].each do |slot|
        expect(response.body).not_to include(azure.secret("free-customer", slot))
      end
    end
  end

  it "keeps a record of who downloads it" do
    sign_in(analyst)
    get "/apim/health-report.json"
    expect(UserHistory.where(custom_type: "apim_customer_health_exported")).to be_empty

    get "/apim/health-report/organisations.csv"
    expect(response.headers["Content-Disposition"]).to include("customer-health-")
    expect(CSV.parse(response.body.delete_prefix("\uFEFF"), headers: true).sole.to_h).to include(
      "Organisation" => "example.org",
      "Successful calls, last 12 months" => "5",
    )
    expect(UserHistory.where(custom_type: "apim_customer_health_exported").sole).to have_attributes(
      acting_user_id: analyst.id,
    )
  end
end
