# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe "Connecting an AI assistant" do
  fab!(:jane) { Fabricate(:user, username: "jane", refresh_auto_groups: true) }
  fab!(:analyst, :user)
  fab!(:team) { Fabricate(:group, users: [analyst]) }

  let(:azure) { FakeAzure.new }
  let(:assistant) { PageObjects::Components::ApimAssistant.new }
  let(:address) { "#{Discourse.base_url}/mcp" }

  before do
    set_up_apim
    SiteSetting.discourse_apim_dashboard_groups = team.id.to_s
    azure.add_account("jane", email: jane.email)
    DiscourseApim::Sync.new.catalogue
    sync
  end

  def allow_assistants(group_id, scope)
    SiteSetting.mcp_server_enabled = true
    DiscourseApim::McpTools::TOOLS.each do |tool|
      McpPrimitive.create!(kind: "tool", identifier: tool::IDENTIFIER, enabled: true)
    end
    McpGroupScope.create!(group_id:, scope:)
  end

  it "tells customers where to connect one, from their keys and the reference" do
    allow_assistants(Group::AUTO_GROUPS[:logged_in_users], DiscourseApim::McpTools::KEYS_SCOPE)
    sign_in(jane)

    visit("/u/jane/apim")
    expect(assistant.open).to have_address(address)
    visit("/apim/reference/growth")
    expect(assistant.open).to have_address(address)
  end

  it "tells your team where to connect one, from the dashboard" do
    allow_assistants(team.id, DiscourseApim::McpTools::CUSTOMERS_SCOPE)
    sign_in(analyst)

    visit("/apim")
    expect(assistant.open).to have_address(address)
  end

  it "says nothing about it on sites that don't let people" do
    sign_in(jane)

    visit("/u/jane/apim")
    expect(assistant).to have_no_section
  end
end
