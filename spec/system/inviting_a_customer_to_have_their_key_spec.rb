# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe "Inviting a customer to have their key" do
  fab!(:admin) { Fabricate(:admin, email: "sam@team.example") }

  let(:azure) { FakeAzure.new }
  let(:dashboard) { PageObjects::Pages::ApimDashboard.new }
  let(:customer_window) { PageObjects::Modals::ApimCustomer.new }
  let(:invite_form) { PageObjects::Pages::InviteForm.new }
  let(:user_menu) { PageObjects::Components::UserMenu.new }
  let(:keys_page) { PageObjects::Pages::ApimKeys.new }

  before do
    Jobs.run_immediately!
    SiteSetting.enable_local_logins_via_code = true
    set_up_apim
    azure.add_account("clinic", email: "it@clinic.example")
    azure.add_account("council", email: "it@council.example")
    sync
  end

  def latest_email
    ActionMailer::Base.deliveries.last
  end

  it "lets your team invite someone, who can see the key as soon as they've joined" do
    Fabricate(:user, username: "lee", email: "lee@clinic.example")
    sign_in(admin)
    dashboard.open.filter_by("needs_owner").open_customer("it@clinic.example")
    customer_window.start_invitation
    expect(customer_window.invitation.field("email")).to have_value("it@clinic.example")

    customer_window.send_invitation("lee@clinic.example")
    expect(customer_window.invitation.field("email")).to have_errors(
      "They already have an account here, as lee, so choose them as the owner instead.",
    )

    customer_window.send_invitation("jo@clinic.example")
    expect(customer_window).to have_flash("Invitation sent to jo@clinic.example")
    expect(customer_window).to have_owner_note("jo@clinic.example was invited on")

    customer_window.close
    expect(dashboard).to have_no_customer("it@clinic.example")
    dashboard.filter_by("invited")
    expect(dashboard).to have_customer("it@clinic.example", "Invited")

    using_session(:jo) do
      visit(latest_email.body.to_s[%r{/invites/\S+}])
      invite_form.request_email_code
      expect(invite_form).to have_email_code_entry
      invite_form.enter_email_code(latest_email.subject[/\d{6}/])
      invite_form.choose_code_signup_username("jo_lane")
      invite_form.continue_code_signup

      user_menu.open
      keys_page.open_from_notification("API key is now yours")
      expect(page).to have_current_path("/u/jo_lane/apim")
      expect(keys_page).to have_key_for("Free")
    end
  end

  it "lets your team change their mind" do
    sign_in(admin)
    dashboard.open.open_customer("it@clinic.example")
    customer_window.start_invitation.send_invitation("jo@clinic.example")
    expect(customer_window).to have_owner_note("jo@clinic.example was invited on")

    customer_window.cancel_invitation
    expect(customer_window).to have_flash("Invitation cancelled")
    expect(customer_window).to have_owner_note("The customer can't see this key here yet.")
    customer_window.close
    expect(dashboard).to have_customer("it@clinic.example", "Customer can't see it")
  end
end
