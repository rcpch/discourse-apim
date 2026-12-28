# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe "Replacing several customers' keys" do
  fab!(:admin) { Fabricate(:admin, email: "sam@team.example") }
  fab!(:ann) { Fabricate(:user, name: "Ann Lee", username: "ann", email: "ann@clinic.example") }

  let(:azure) { FakeAzure.new }
  let(:dashboard) { PageObjects::Pages::ApimDashboard.new }
  let(:ask_window) { PageObjects::Modals::ApimAskToReplace.new }
  let(:unused_window) { PageObjects::Modals::ApimReplaceUnused.new }
  let(:keys_page) { PageObjects::Pages::ApimKeys.new }
  let(:toasts) { PageObjects::Components::Toasts.new }

  before do
    Jobs.run_immediately!
    set_up_apim
    SiteSetting.discourse_apim_confirm_before_showing_keys = false
    %w[clinic council school].each do |name|
      email = name == "clinic" ? ann.email : "it@#{name}.example"
      azure.add_account(name, email:, created: 2.years.ago.iso8601)
    end
    azure.record("free-school", 1.hour.ago, success: 5)
    sync
  end

  it "asks them all by a date, gives each a spare nobody's seen, and shows who's finished" do
    sign_in(admin)
    dashboard.open.ask_to_replace
    expect(ask_window.people).to have_only("@ann" => "Free")
    expect(ask_window).to have_note("Customers can't see 2 more keys on this list")
    ask_window.write_reason("Old keys aren't safe.").replace_spares.send_messages(1)
    expect(toasts).to have_success("Your message is on its way")
    dashboard.filter_by("asked_to_replace")
    expect(dashboard).to have_customers("Ann Lee")

    sign_in(ann)
    keys_page.visit_for(ann)
    expect(keys_page).to have_notice("Please replace this key by", "Old keys aren't safe.")
    keys_page.check_and_replace_key(azure.secret("free-clinic").last(4))
    expect(keys_page).to have_keys_while_replacing(
      azure.secret("free-clinic", "secondary", 1),
      azure.secret("free-clinic", "primary", 0),
    )

    sign_in(admin)
    dashboard.open.filter_by("replacing")
    expect(dashboard).to have_customers("Ann Lee")

    sign_in(ann)
    keys_page.visit_for(ann).turn_off_old_key
    expect(keys_page).to have_no_notice

    sign_in(admin)
    dashboard.open.filter_by("replaced")
    expect(dashboard).to have_customer("Ann Lee", "Replaced on")
  end

  it "replaces the ones nobody's used for a year, apart from any that are left out" do
    DiscourseApim::Sync.stubs(:known_from).returns(18.months.ago)
    sign_in(admin)
    dashboard.open.filter_by("idle").replace_unused_keys
    expect(unused_window.people).to have_only("Ann Lee" => "Free", "it@council.example" => "Free")

    unused_window.people.leave_out("Ann Lee")
    unused_window.write_reason("They might not be safe.").replace_keys(1)
    expect(toasts).to have_success("The key is being replaced")
    dashboard.filter_by("replaced")
    expect(dashboard).to have_customers("it@council.example")
    expect(azure.replaced.map(&:first).uniq).to eq(["free-council"])
  end
end
