# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::UsageReportsController do
  let(:azure) { FakeAzure.new }

  fab!(:analyst, :user)
  fab!(:customer) { Fabricate(:user, email: "customer@example.org") }
  fab!(:team) { Fabricate(:group, users: [analyst]) }

  before do
    freeze_time Time.utc(2026, 12, 24, 14, 30)
    set_up_apim
    SiteSetting.discourse_apim_dashboard_groups = team.id.to_s
    azure.add_account("customer", email: "customer@example.org")
    sync
    add_calls("free-customer", [1, 30], 5)
  end

  describe "#show" do
    it "is for people who can see the dashboard" do
      %w[/apim/usage /apim/usage.json /apim/usage.csv].each do |path|
        sign_in(analyst)
        get path
        expect(response.status).to eq(200)

        sign_in(customer)
        get path
        expect(response.status).to eq(404)

        sign_out
        get path
        expect(response.status).to eq(404)
      end
    end

    it "has the current year, and which others there are" do
      sign_in(analyst)
      get "/apim/usage.json"

      report = response.parsed_body
      expect(report).to include(
        "ready" => true,
        "can_manage" => false,
        "to_contact" => 0,
        "period" => {
          "id" => "2026",
          "name" => "2026 so far",
        },
      )
      expect(report["totals"]).to include("calls" => 10, "organisations" => 1)
      expect(report["monthly_totals"].size).to eq(12)
      expect(report["years"].pluck("id")).to eq(%w[2026 2025])
      expect(report["years"].last["months"]).to eq(
        [{ "id" => "2025-12", "name" => "December 2025" }],
      )
      expect(report["organisations"].sole).to include("name" => "example.org", "calls" => 10)
    end

    it "can have a month instead" do
      sign_in(analyst)
      get "/apim/usage.json", params: { period: "2026-11" }
      expect(response.parsed_body["period"]).to include("name" => "November 2026")
      expect(response.parsed_body).not_to include("monthly_totals")
      expect(response.parsed_body["organisations"].sole).to include("months" => [5], "calls" => 5)

      get "/apim/usage.json", params: { period: "2025-11" }
      expect(response.status).to eq(404)
    end

    it "never includes a key" do
      sign_in(analyst)
      %w[json csv].each do |format|
        get "/apim/usage.#{format}"
        %w[primary secondary].each do |slot|
          expect(response.body).not_to include(azure.secret("free-customer", slot))
        end
      end
    end

    it "keeps a record of who downloads it" do
      sign_in(analyst)
      get "/apim/usage.json"
      expect(UserHistory.where(custom_type: "apim_usage_exported")).to be_empty

      get "/apim/usage.csv", params: { period: "2026-11" }
      expect(response.headers["Content-Disposition"]).to include('"api-usage-2026-11.csv"')
      expect(CSV.parse(response.body.delete_prefix("\uFEFF"), headers: true).sole.to_h).to include(
        "Organisation" => "example.org",
        "November 2026" => "5",
      )
      expect(UserHistory.where(custom_type: "apim_usage_exported").sole).to have_attributes(
        acting_user_id: analyst.id,
        details: "period: 2026-11",
      )

      # There'll be more to come
      get "/apim/usage.csv"
      expect(response.headers["Content-Disposition"]).to include('"api-usage-2026-2026-12-24.csv"')
    end
  end
end
