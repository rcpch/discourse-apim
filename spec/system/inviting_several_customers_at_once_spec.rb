# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe "Inviting several customers at once" do
  fab!(:admin) { Fabricate(:admin, email: "sam@team.example") }
  fab!(:manager) { Fabricate(:user, email: "alex@team.example") }
  fab!(:managers) { Fabricate(:group, users: [manager]) }

  let(:azure) { FakeAzure.new }
  let(:dashboard) { PageObjects::Pages::ApimDashboard.new }
  let(:invite_window) { PageObjects::Modals::ApimBulkInvite.new }
  let(:toasts) { PageObjects::Components::Toasts.new }

  before do
    Jobs.run_immediately!
    set_up_apim
    SiteSetting.must_approve_users = true
    SiteSetting.discourse_apim_dashboard_groups = managers.id.to_s
    SiteSetting.discourse_apim_manager_groups = managers.id.to_s
    SiteSetting.invite_allowed_groups = managers.id.to_s
    azure.add_account("clinic", email: "it@clinic.example")
    azure.add_account("clinic-test", email: "it@clinic.example")
    azure.add_account("council", email: "it@council.example")
    azure.add_account("school", email: "it@school.example")
    azure.add_account("colleague", email: "placeholder@team.example")
    sync
  end

  def emails
    ActionMailer::Base.deliveries
  end

  it "lets an admin email everyone who can't see their keys, apart from anyone they leave out" do
    ScreenedEmail.block("it@school.example")
    sign_in(admin)
    dashboard.open
    expect(dashboard).to have_no_way_to_invite_customers

    dashboard.filter_by("needs_owner").invite_customers
    expect(invite_window.people).to have_only(
      "it@clinic.example" => "2 keys, 0 calls in 30 days",
      "it@council.example" => "Free",
      "it@school.example" => "Free",
    )
    expect(invite_window).to have_content("There's nobody we can invite for 1 more key")
    expect(invite_window).to have_content("This site approves new members")

    invite_window.write_message("Come and see your keys").send_invitations(3)
    expect(invite_window).to have_problem("We can't invite it@school.example")

    invite_window.people.leave_out("it@school.example")
    invite_window.send_invitations(2)
    expect(toasts).to have_success("2 invitations sent")
    expect(invite_window).to be_closed
    expect(dashboard).to have_customer("it@school.example", "Customer can't see it")
    expect(dashboard).to have_no_customer("it@clinic.example")
    dashboard.filter_by("invited")
    expect(dashboard).to have_customer("it@council.example", "Invited")

    expect(emails.map { |email| email.to.sole }).to contain_exactly(
      "it@clinic.example",
      "it@council.example",
    )
    expect(emails.map { |email| email.body.to_s }).to all(include("Come and see your keys"))
  end

  it "isn't offered to people who can only invite customers one at a time" do
    sign_in(manager)
    dashboard.open.filter_by("needs_owner")

    expect(dashboard).to have_no_way_to_invite_customers
  end
end
