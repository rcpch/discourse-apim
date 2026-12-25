# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::PreferencesController do
  let(:azure) { FakeAzure.new }
  let(:row) { recipient(jane, jane).tap(&:save!) }

  fab!(:jane) { Fabricate(:user, email: "jane@example.com") }
  fab!(:group)
  fab!(:member) { Fabricate(:user).tap { |user| group.add(user) } }

  before do
    set_up_apim
    SiteSetting.discourse_apim_reports_enabled = true
    SiteSetting.discourse_apim_alerts_enabled = true
  end

  def recipient(user, owner)
    DiscourseApim::Recipient.for_user(user, owner)
  end

  describe "#show" do
    it "changes nothing until the form is sent" do
      get "/apim/preferences/#{row.token}", params: { frequency: "never" }
      expect(response.body).to include("jane@example.com")
      expect(row.reload.frequency).to eq("monthly")

      post "/apim/preferences/#{row.token}", params: { frequency: "never" }
      expect(row.reload.frequency).to eq("never")
    end

    it "needs a valid link" do
      get "/apim/preferences/nonsense"
      expect(response.status).to eq(404)
    end

    it "works on a site where everything else needs a login" do
      SiteSetting.login_required = true
      get "/apim/preferences/#{row.token}"
      expect(response.status).to eq(200)
    end
  end

  describe "#update" do
    it "supports one-click unsubscribe" do
      post "/apim/preferences/#{row.token}", params: { "List-Unsubscribe" => "One-Click" }
      expect(row.reload.frequency).to eq("never")
    end

    it "works for the team's summary, while they can see the dashboard" do
      team = Fabricate(:group, users: [member])
      SiteSetting.discourse_apim_dashboard_groups = team.id.to_s
      summary = DiscourseApim::Recipient.for_team(member).tap(&:save!)

      get "/apim/preferences/#{summary.token}"
      expect(response.body).to include("every customer", 'value="monthly"')
      expect(response.body).not_to include('value="attention"')
      post "/apim/preferences/#{summary.token}", params: { frequency: "weekly" }
      expect(summary.reload.frequency).to eq("weekly")

      expect(summary.entitled?).to eq(true)
      team.remove(member)
      expect(DiscourseApim::Recipient.find(summary.id).entitled?).to eq(false)
    end
  end
end
