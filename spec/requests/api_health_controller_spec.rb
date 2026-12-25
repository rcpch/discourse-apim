# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::ApiHealthController do
  fab!(:analyst, :user)
  fab!(:customer, :user)
  fab!(:team) { Fabricate(:group, users: [analyst]) }

  let(:azure) { FakeAzure.new }

  before do
    freeze_time Time.utc(2026, 12, 24, 14, 30)
    set_up_apim
    SiteSetting.discourse_apim_dashboard_groups = team.id.to_s
    azure.add_account("customer", email: customer.email)
    sync
    add_api_usage(4..60, average_ms: 300)
    add_api_usage(1..3, average_ms: 900, failed: 1, slow: 40)
  end

  describe "#show" do
    it "is for people who can see the dashboard" do
      %w[/apim/api-health /apim/api-health.json /apim/api-health.csv].each do |path|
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

    it "says how each API is doing, and what problems there have been" do
      sign_in(analyst)
      get "/apim/api-health.json"

      report = response.parsed_body
      expect(report).to include(
        "ready" => true,
        "known_from" => "2026-10-25",
        "failures_known" => true,
        "to_contact" => 0,
        "api_problems" => 1,
      )
      expect(report["apis"].sole.except("days")).to eq(
        "id" => "growth",
        "name" => "Growth API",
        "path" => "/apim/reference/growth",
        "status" => "slow",
        "since" => "2026-12-21",
        "calls" => 600,
        "failed" => 3,
        "slow" => 120,
        "average_ms" => 600.0,
        "usual_ms" => 300.0,
      )
      expect(report["problems"].sole).to eq(
        "api" => "Growth API",
        "kind" => "slow",
        "from" => "2026-12-21",
        "to" => "2026-12-23",
        "current" => true,
        "calls" => 300,
        "failed" => 3,
        "average_ms" => 900.0,
        "usual_ms" => 300.0,
        "keys_failed" => 0,
        "keys_used" => 4,
      )
    end

    it "has a bar for each of the last 90 days, apart from ones without any calls" do
      sign_in(analyst)
      get "/apim/api-health.json"

      days = response.parsed_body["apis"].sole["days"]
      expect(days.size).to eq(90)
      expect(days[28..29]).to eq([nil, { "average_ms" => 300, "problem" => nil }])
      expect(days.last(2)).to eq([{ "average_ms" => 900, "problem" => "slow" }, nil])
    end

    it "can be downloaded" do
      sign_in(analyst)
      get "/apim/api-health.csv"

      rows = CSV.parse(response.body.delete_prefix("\uFEFF"), headers: true)
      expect(response.headers["Content-Disposition"]).to include('"api-health-2026-12-24.csv"')
      expect(rows.size).to eq(60)
      expect(rows.first.to_h).to include("Date (UTC)" => "2026-10-25", "API" => "Growth API")
    end
  end
end
