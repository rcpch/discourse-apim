# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe "API keys pages" do
  fab!(:jane) do
    Fabricate(:user, username: "jane", password: "correct horse 9", created_at: 1.year.ago)
  end
  fab!(:hospital) do
    Fabricate(:group, name: "hospital", full_name: "Northshire Hospital").tap { |g| g.add(jane) }
  end

  let(:azure) { FakeAzure.new }
  let(:dialog) { PageObjects::Components::Dialog.new }

  before { set_up_apim }

  def give_hospital_a_key
    azure.add_account("northshire", email: "it@northshire.example", product: "paid")
    azure.record("paid-northshire", 2.hours.ago, success: 1234, other: 6)
    sync
    key("paid-northshire").update!(group_id: hospital.id, assigned: true)
  end

  it "gives a newcomer a key, once they've confirmed it's them" do
    sync
    sign_in(jane)

    visit("/u/jane/summary")
    find(".user-nav__apim a").click
    expect(page).to have_css(".apim-plan strong", text: "small")
    get_free_key
    expect(page).to have_css(".apim-key .apim-about", text: "Charts in our patient record")
    find(".apim-show-key").click

    expect(dialog).to have_content(I18n.t("js.user.confirm_access.title"))
    find(".dialog-container #password").fill_in(with: "correct horse 9")
    find(".dialog-container .btn-primary").click

    secret = azure.secret("free-#{azure.users.keys.sole}")
    expect(page).to have_css("code", text: secret)
    find(".apim-show-key").click
    expect(page).to have_no_css("code", text: secret)
  end

  it "asks people to log in again if there's no other way to confirm it's them" do
    skip "Discourse 2026.12 added this" if !defined?(Auth::SessionConfirmation)
    SiteSetting.enable_local_logins_via_email = false
    jane.user_password.destroy!
    give_hospital_a_key
    sign_in(jane)

    visit("/g/hospital/apim")
    find(".apim-show-key").click
    expect(dialog).to have_content(I18n.t("js.user.confirm_access.external_login_required"))
    dialog.click_ok
    expect(page).to have_no_css("code", text: azure.secret("paid-northshire"))
  end

  it "gives the time a limit resets on the day it does" do
    azure.add_account("jane", email: jane.email, created: (30.days.ago + 3.hours).iso8601)
    azure.record("free-jane", 1.hour.ago, success: 250)
    sync
    sign_in(jane)

    visit("/u/jane/apim")
    expect(page).to have_css(".apim-allowance", text: /Resets \w+day \d+:\d\d/)
  end

  it "helps someone new ask about their key" do
    team = Fabricate(:group, name: "api-team", messageable_level: Group::ALIAS_LEVELS[:everyone])
    SiteSetting.discourse_apim_team_group = team.id
    jane.update!(trust_level: TrustLevel[0])
    give_hospital_a_key
    azure.record_error("paid-northshire", 2.hours.ago, 422, calls: 3)
    sync
    sign_in(jane)

    visit("/g/hospital/apim")
    find(".apim-ask").click
    composer = PageObjects::Components::Composer.new
    expect(composer).to have_input_title("Help with my API key (Paid)")
    composer.type_content("We changed nothing")
    find("#reply-control .save-or-cancel .create").click

    expect(page).to have_css(".topic-post .cooked", text: "We changed nothing")
    message = Topic.private_messages.last
    expect(message.allowed_groups).to eq([team])
    expect(message.first_post.raw).to include(
      "* Reference: paid-northshire\n* Group: Northshire Hospital",
      "* 422 Values not accepted: Growth API, 3 calls",
      "**What I need help with**\n\nWe changed nothing",
    )
  end

  it "replaces a group's key without downtime" do
    SiteSetting.discourse_apim_confirm_before_showing_keys = false
    give_hospital_a_key
    sign_in(jane)

    visit("/g/hospital")
    find(".group-nav__apim a").click
    expect(page).to have_css(".apim-figure", text: "1,240")

    find(".apim-replace-key").click
    dialog.click_yes
    expect(page).to have_css(
      ".apim-replacing code",
      text: azure.secret("paid-northshire", "primary", 0),
    )
    expect(page).to have_css(
      ".apim-replacing code",
      text: azure.secret("paid-northshire", "secondary", 0),
    )
    expect(azure.replaced).to be_empty

    find(".apim-finish-replacing").click
    dialog.click_danger
    expect(page).to have_no_css(".apim-replacing")
    expect(azure.replaced).to eq([%w[paid-northshire primary]])

    find(".apim-show-key").click
    expect(page).to have_css("code", text: azure.secret("paid-northshire", "secondary", 0))
  end

  it "lets each person choose how often they get reports" do
    SiteSetting.discourse_apim_reports_enabled = true
    give_hospital_a_key
    sign_in(jane)

    visit("/g/hospital/apim")
    expect(page).to have_checked_field("apim-report-frequency", with: "monthly")
    choose("apim-report-frequency", option: "weekly")
    expect(page).to have_css(".apim-saved .d-icon")

    recipient = DiscourseApim::Recipient.find_by!(user: jane, owner_group: hospital)
    expect(recipient.frequency).to eq("weekly")
  end

  it "keeps people's place when they use a keyboard" do
    SiteSetting.discourse_apim_confirm_before_showing_keys = false
    SiteSetting.discourse_apim_reports_enabled = true
    SiteSetting.discourse_apim_alerts_enabled = true
    sync
    sign_in(jane)
    visit("/u/jane/apim")

    find(".apim-plan[data-plan='free'] .btn").send_keys(:enter)
    expect(page).to have_css("#apim-about-new input:focus")
    find(".apim-plan .btn-flat").send_keys(:enter)
    expect(page).to have_css(".apim-plan[data-plan='free'] .btn:focus")

    find(".apim-plan[data-plan='free'] .btn").send_keys(:enter)
    find("#apim-about-new textarea").fill_in(with: "Charts")
    find("#apim-about-new input").send_keys("Hospital", :enter)
    expect(page).to have_css(".apim-key h3:focus")

    find(".apim-about .btn").send_keys(:enter)
    expect(page).to have_css(".apim-key input:focus")
    find(".apim-key input").send_keys(" 2", :enter)
    expect(page).to have_css(".apim-about", text: "Hospital 2")
    expect(page).to have_css(".apim-about .btn:focus")

    find(".apim-show-key").send_keys(:enter)
    expect(page).to have_css("code", text: azure.secret("free-#{azure.users.keys.sole}"))
    expect(page).to have_css(".apim-show-key:focus")

    find(".apim-replace-key").send_keys(:enter)
    dialog.click_yes
    expect(page).to have_css(".apim-replacing h4:focus")

    # The second might come before the first is saved
    find(".apim-reports input[value='monthly']").send_keys(:down)
    find(".apim-reports input[value='attention']").send_keys(:down)
    expect(page).to have_css(".apim-reports input[value='never']:checked:focus")
    try_until_success do
      expect(DiscourseApim::Recipient.find_by!(user: jane).frequency).to eq("never")
    end
    expect(page).to have_css(".apim-reports input[value='never']:checked:focus")
  end
end
