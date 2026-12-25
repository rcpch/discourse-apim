# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe "Using an API key" do
  fab!(:jane) do
    Fabricate(:user, username: "jane", password: "correct horse 9", created_at: 1.year.ago)
  end
  fab!(:hospital) do
    Fabricate(:group, name: "hospital", full_name: "Northshire Hospital").tap { |g| g.add(jane) }
  end

  let(:azure) { FakeAzure.new }
  let(:dialog) { PageObjects::Components::Dialog.new }
  let(:keys_page) { PageObjects::Pages::ApimKeys.new }
  let(:report_choice) { PageObjects::Components::ApimReportChoice.new }
  let(:composer) { PageObjects::Components::Composer.new }
  let(:message) { PageObjects::Pages::Topic.new }

  before { set_up_apim }

  def give_hospital_a_key
    azure.add_account("northshire", email: "it@northshire.example", product: "paid")
    azure.record("paid-northshire", 2.hours.ago, success: 1234, other: 6)
    sync
    key("paid-northshire").update!(group_id: hospital.id, assigned: true)
  end

  def confirm_with_password(password)
    expect(dialog).to have_content(I18n.t("js.user.confirm_access.title"))
    find(".dialog-container #password").fill_in(with: password)
    find(".dialog-container .btn-primary").click
  end

  it "gives a newcomer a key, once they've confirmed it's them" do
    sync
    sign_in(jane)

    keys_page.open_from_profile(jane)
    expect(keys_page).to have_plan("small")
    keys_page.get_key(
      "free",
      organisation: "Northshire Hospital",
      purpose: "Charts in our patient record",
    )
    expect(keys_page).to have_about("Charts in our patient record")

    keys_page.show_key
    confirm_with_password("correct horse 9")
    secret = azure.secret("free-#{azure.users.keys.sole}")
    expect(keys_page).to have_secret(secret)
    keys_page.show_key
    expect(keys_page).to have_no_secret(secret)
  end

  it "asks people to log in again if there's no other way to confirm it's them" do
    skip "Discourse 2026.12 added this" if !defined?(Auth::SessionConfirmation)
    SiteSetting.enable_local_logins_via_email = false
    jane.user_password.destroy!
    give_hospital_a_key
    sign_in(jane)

    keys_page.visit_for_group(hospital).show_key
    expect(dialog).to have_content(I18n.t("js.user.confirm_access.external_login_required"))
    dialog.click_ok
    expect(keys_page).to have_no_secret(azure.secret("paid-northshire"))
  end

  it "gives the time a limit resets on the day it does" do
    azure.add_account("jane", email: jane.email, created: (30.days.ago + 3.hours).iso8601)
    azure.record("free-jane", 1.hour.ago, success: 250)
    sync
    sign_in(jane)

    keys_page.visit_for(jane)
    expect(keys_page).to have_allowance(/Resets \w+day \d+:\d\d/)
  end

  it "helps someone new ask about their key" do
    team = Fabricate(:group, name: "api-team", messageable_level: Group::ALIAS_LEVELS[:everyone])
    SiteSetting.discourse_apim_team_group = team.id
    jane.update!(trust_level: TrustLevel[0])
    give_hospital_a_key
    azure.record_error("paid-northshire", 2.hours.ago, 422, calls: 3)
    sync
    sign_in(jane)

    keys_page.visit_for_group(hospital).ask_for_help
    expect(composer).to have_input_title("Help with my API key (Paid)")
    composer.type_content("We changed nothing")
    composer.create

    expect(message).to have_post_content(post_number: 1, content: "Reference: paid-northshire")
    expect(message).to have_post_content(post_number: 1, content: "Group: Northshire Hospital")
    expect(message).to have_post_content(
      post_number: 1,
      content: "422 Values not accepted: Growth API, 3 calls",
    )
    expect(message).to have_post_content(post_number: 1, content: "We changed nothing")
    expect(message).to have_content("api-team")
  end

  it "replaces a group's key without downtime" do
    SiteSetting.discourse_apim_confirm_before_showing_keys = false
    give_hospital_a_key
    sign_in(jane)

    keys_page.open_from_group(hospital)
    expect(keys_page).to have_figure("1,240")

    keys_page.start_replacing_key
    expect(keys_page).to have_keys_while_replacing(
      azure.secret("paid-northshire", "primary", 0),
      azure.secret("paid-northshire", "secondary", 0),
    )
    expect(azure.replaced).to be_empty

    keys_page.turn_off_old_key
    expect(keys_page).to have_no_replacement
    expect(azure.replaced).to eq([%w[paid-northshire primary]])

    keys_page.show_key
    expect(keys_page).to have_secret(azure.secret("paid-northshire", "secondary", 0))
  end

  it "lets each person choose how often they get reports" do
    SiteSetting.discourse_apim_reports_enabled = true
    give_hospital_a_key
    sign_in(jane)

    keys_page.visit_for_group(hospital)
    expect(report_choice).to have_choice("monthly")
    report_choice.choose("weekly")
    expect(report_choice).to have_saved

    keys_page.visit_for_group(hospital)
    expect(report_choice).to have_choice("weekly")
  end

  context "with a keyboard" do
    before do
      SiteSetting.discourse_apim_confirm_before_showing_keys = false
      SiteSetting.discourse_apim_reports_enabled = true
      SiteSetting.discourse_apim_alerts_enabled = true
      sync
      sign_in(jane)
      keys_page.visit_for(jane)
    end

    it "keeps people's place while they get, change and replace a key" do
      keys_page.press_get_key("free")
      expect(keys_page).to have_focused_new_key_form
      keys_page.press_cancel
      expect(keys_page).to have_focused_plan("free")

      keys_page.press_get_key("free")
      keys_page.press_enter_in_new_key_form(organisation: "Hospital", purpose: "Charts")
      expect(keys_page).to have_focused_key

      keys_page.press_edit.add_to_organisation(" 2")
      expect(keys_page).to have_about("Hospital 2")
      expect(keys_page).to have_focused_edit

      keys_page.press_show_key
      expect(keys_page).to have_secret(azure.secret("free-#{azure.users.keys.sole}"))
      expect(keys_page).to have_focused_show_key

      keys_page.press_replace_key
      expect(keys_page).to have_focused_replacement
    end

    it "saves the last choice when they move through them quickly" do
      keys_page.get_key("free", organisation: "Hospital", purpose: "Charts")

      # The second might come before the first is saved
      report_choice.press_down_from("monthly").press_down_from("attention")
      expect(report_choice).to have_focused_choice("never")
      expect(report_choice).to have_saved
      expect(report_choice).to have_focused_choice("never")

      keys_page.visit_for(jane)
      expect(report_choice).to have_choice("never")
    end
  end
end
