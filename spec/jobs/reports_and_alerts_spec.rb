# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe "Sending reports and alerts", type: :job do
  let(:azure) { FakeAzure.new }
  let(:sid) { "free-jane" }

  fab!(:jane) { Fabricate(:user, email: "jane@example.com") }

  before do
    freeze_time Time.utc(2027, 1, 4, 9, 30) # a Monday, and the first weekday after New Year's Day
    set_up_apim
    SiteSetting.discourse_apim_reports_enabled = true
    SiteSetting.discourse_apim_alerts_enabled = true
    azure.add_account("jane", email: jane.email)
    azure.add_account("other", email: "other@example.org", product: "paid")
    azure.record(sid, Time.utc(2026, 11, 10), success: 1000)
    azure.record(sid, Time.utc(2026, 12, 10), success: 1200, other: 34)
    update
    Jobs.run_immediately!
    ActionMailer::Base.deliveries.clear
  end

  def update
    azure.record("paid-other", 1.minute.ago, success: 1)
    DiscourseApim::Sync.run
  end

  def run_reports
    ActionMailer::Base.deliveries.clear
    Jobs::DiscourseApim::ScheduleReports.new.execute({})
    ActionMailer::Base.deliveries.dup
  end

  def choose(frequency, **options)
    DiscourseApim::Recipient.for_user(jane, jane).update!(frequency: frequency, **options)
  end

  it "sends last month's report once" do
    email = run_reports.sole

    expect(email.to).to eq([jane.email])
    expect(email.subject).to include("Your API usage for December 2026: 1,234 calls")
    text = email.text_part.decoded
    expect(text).to include(
      "up 23% from 1,000 the month before",
      "34 calls rejected (3%)",
      "/u/#{jane.username}/apim",
    )
    expect(email.html_part.decoded).to include("1,234 calls", "/apim/preferences/")
    expect(email.header["List-Unsubscribe"].value).to include("/apim/preferences/")
    expect(email.to_s).not_to include(azure.secret(sid), azure.secret(sid, "secondary"))

    expect(run_reports).to be_empty
  end

  it "compares a guide limit with the month it's about" do
    DiscourseApim::Plan.find_by!(azure_id: "free").update!(
      quota_calls: nil,
      guide_calls_per_month: 1000,
    )
    add_usage(key(sid), Time.utc(2027, 1, 2), hourly: false, success: 5)

    expect(run_reports.sole.text_part.decoded).to include(
      "1,200 successful calls, from a guide of 1,000 a month.",
    )

    choose("weekly")
    expect(run_reports.sole.text_part.decoded).to include("5 successful calls so far this month")
  end

  it "waits for a weekday, the morning, and Azure's figures" do
    freeze_time Time.utc(2027, 1, 4, 7, 30)
    expect(run_reports).to be_empty

    freeze_time Time.utc(2027, 1, 4, 12)
    expect(run_reports).to be_empty # no update for hours

    [Time.utc(2027, 1, 1, 12), Time.utc(2027, 1, 2, 12)].each do |time| # New Year's Day and a Saturday
      freeze_time time
      PluginStore.set("discourse-apim", "last_synced_at", time.iso8601)
      expect(run_reports).to be_empty
    end
  end

  it "doesn't send old reports when they're first turned on" do
    freeze_time Time.utc(2027, 1, 20, 9, 30)
    update
    expect(run_reports).to be_empty
  end

  it "doesn't report on a month it only has part of" do
    azure.first_logged_call = Time.utc(2026, 12, 9)
    DiscourseApim::Sync.start_afresh
    update
    expect(run_reports).to be_empty

    azure.first_logged_call = Time.utc(2026, 11, 20)
    DiscourseApim::Sync.start_afresh
    update
    text = run_reports.sole.text_part.decoded
    expect(text).to include("1,234 calls")
    expect(text).not_to include("the month before")
  end

  it "waits when nobody at all is calling, as the logs have probably stopped" do
    freeze_time Time.utc(2027, 2, 1, 9)
    DiscourseApim::Sync.run
    expect(run_reports).to be_empty

    update
    expect(run_reports.sole.subject).to include("No API calls in January 2027")
  end

  it "does nothing when turned off" do
    SiteSetting.discourse_apim_reports_enabled = false
    expect(run_reports).to be_empty
  end

  it "respects each person's choice" do
    %w[never attention].each do |frequency|
      choose(frequency)
      expect(run_reports).to be_empty
    end

    choose("weekly")
    add_usage(key(sid), Time.utc(2027, 1, 1), hourly: false, success: 7)
    expect(run_reports.sole.subject).to include("the week of 28 December: 7 calls")
  end

  it "sends one email when a key stops being used, then nothing" do
    freeze_time Time.utc(2027, 2, 1, 9)
    update
    expect(run_reports.sole.subject).to include("No API calls in January 2027")

    freeze_time Time.utc(2027, 3, 1, 9)
    update
    expect(run_reports).to be_empty
  end

  it "doesn't ask if they still need a key that's been turned off" do
    azure.subscriptions[sid]["properties"]["state"] = "suspended"
    freeze_time Time.utc(2027, 2, 1, 9)
    update

    expect(run_reports).to be_empty
  end

  it "never writes to people who haven't used their key" do
    newcomer = Fabricate(:user, email: "newcomer@example.com")
    azure.add_account("newcomer", email: newcomer.email)
    update
    expect(run_reports.flat_map(&:to)).to eq([jane.email])
  end

  it "sends daily during a launch, even with no calls" do
    choose("never", go_live_until: Date.new(2027, 1, 10))
    expect(run_reports.sole.subject).to include("No API calls")
  end

  it "tells everyone in a group, except people who've left" do
    group = Fabricate(:group)
    stayer = Fabricate(:user)
    leaver = Fabricate(:user)
    [stayer, leaver].each { |user| group.add(user) }
    key(sid).update!(group_id: group.id, user_id: nil, assigned: true)
    DiscourseApim::Recipient.for_user(leaver, group).save!
    group.remove(leaver)

    expect(run_reports.flat_map(&:to)).to eq([stayer.email])
  end

  it "asks what a key is for, until somebody says" do
    ask = I18n.t("discourse_apim.report.ask_purpose")
    expect(run_reports.sole.text_part.decoded).to include(ask)

    DiscourseApim::Recipient.update_all(last_period: nil)
    key(sid).update!(purpose: "Charts")
    expect(run_reports.sole.text_part.decoded).not_to include(ask)
  end

  describe "the team's summary" do
    fab!(:member, :user)
    fab!(:analyst, :user)
    fab!(:team) { Fabricate(:group, users: [member]) }

    before do
      SiteSetting.discourse_apim_team_group = team.id
      SiteSetting.discourse_apim_dashboard_groups = [team, Fabricate(:group, users: [analyst])].map(
        &:id
      ).join("|")
      choose("never")
    end

    it "goes to the team once, and anyone else who's asked for it" do
      expect(run_reports.flat_map(&:to)).to eq([member.email])
      expect(run_reports).to be_empty

      DiscourseApim::Recipient.for_team(analyst).update!(frequency: "monthly")
      expect(run_reports.flat_map(&:to)).to eq([analyst.email])
    end

    it "stops for anyone who can't see the dashboard any more" do
      SiteSetting.discourse_apim_dashboard_groups = "1"
      expect(run_reports).to be_empty
    end

    it "says how things are going, and who to contact" do
      add_blocked(sid, 3, 5)
      key("paid-other").update!(arrangement: "paying")
      add_usage(key("paid-other"), Time.utc(2026, 12, 1), hourly: false, success: 7)
      DiscourseApim::ApiUsage.delete_all
      add_api_usage([5, *11..40], calls: 1000, average_ms: 300)
      add_api_usage(8..10, calls: 1000, average_ms: 700)
      add_api_usage(7, calls: 1000, average_ms: 300, failed: 251, keys_failed: 4)
      add_api_usage(6, calls: 1000, average_ms: 300, failed: 100, keys_failed: 4)

      email = run_reports.sole
      expect(email.subject).to include("December 2026: 1,241 calls, 1 customer to contact")
      text = email.text_part.decoded
      expect(text).to include(
        "up 24% from 1,000 the month before",
        "Made with 2 keys",
        "Who to contact\n\n- #{jane.name}: 5 calls were blocked on 1 day of the last 90",
        "How your APIs did\n\n- Growth API: 30,000 calls, 98.83% worked, 0.34 seconds on average. " \
          "18% of calls failed from 28 December to 29 December. " \
          "Calls took 0.7 seconds from 25 December to 27 December, and usually take 0.3.\n",
        "Most calls\n\n- #{jane.name}: 1,234 calls, up 23% from 1,000 the month before, Free\n" \
          "- other@example.org: 7 calls, none the month before, Paying",
        "Used for the first time\n\n- other@example.org: Paid",
        "/apim/follow-up",
        "Weekly: ",
      )
      expect(text).not_to include("%{", "translation missing", "attention")
      expect(email.html_part.decoded).to include("Who to contact", "/apim/preferences/")
    end
  end

  it "sends alerts by email and notification" do
    azure.record(sid, 1.minute.ago, success: 240)
    Jobs::DiscourseApim::Sync.new.execute({})

    notification = jane.notifications.sole
    expect(notification.notification_type).to eq(DiscourseApim::NOTIFICATION_TYPE)
    expect(notification.data_hash[:path]).to eq("/u/#{jane.username}/apim")
    email = ActionMailer::Base.deliveries.sole
    expect(email.subject).to match(/API limit reached|% of your API limit used/)

    ActionMailer::Base.deliveries.clear
    Jobs::DiscourseApim::Sync.new.execute({})
    expect(ActionMailer::Base.deliveries).to be_empty
  end

  it "says when it's the API that's to blame, instead of asking people to check their system" do
    alert =
      DiscourseApim::Alert.create!(
        key: key(sid),
        kind: "errors",
        period: Time.now.utc.iso8601,
        details: {
          calls: 50,
          rejected: 40,
          percent: 80,
          api: "Growth API",
        },
      )
    alert.deliver

    expect(jane.notifications.sole.data_hash).to include("kind" => "errors_api")
    text = ActionMailer::Base.deliveries.sole.text_part.decoded
    expect(text).to include("There's a problem with Growth API", "40 of your 50 calls (80%)")
    expect(text).not_to include("Check whether", "translation missing", "%{")
  end

  it "tells your team when an API starts failing, along with the next update" do
    team = Fabricate(:group, users: [Fabricate(:user)])
    SiteSetting.discourse_apim_team_group = team.id
    SiteSetting.discourse_apim_dashboard_groups = team.id.to_s
    30.times { azure.record(sid, 1.minute.ago, failed: 1) }
    Jobs::DiscourseApim::Sync.new.execute({})

    expect(team.users.sole.notifications.map(&:data_hash)).to eq(
      [{ "kind" => "team.api_failing", "api" => "Growth API", "path" => "/apim/api-health" }],
    )
  end

  it "tells people their calls won't be blocked when they pass a guide limit" do
    DiscourseApim::Plan.find_by!(azure_id: "free").update!(
      quota_calls: nil,
      guide_calls_per_month: 200,
    )
    DiscourseApim::Sync.any_instance.stubs(:catalogue_stale?).returns(false)
    azure.record(sid, 1.minute.ago, success: 240)
    Jobs::DiscourseApim::Sync.new.execute({})

    email = ActionMailer::Base.deliveries.sole
    expect(email.subject).to include("You've passed your plan's guide of 200 API calls")
    expect(email.text_part.decoded).to include("Nothing will be blocked")
    expect(email.text_part.decoded).not_to include("being blocked")
  end

  it "doesn't send alerts to people who asked for nothing" do
    choose("never")
    azure.record(sid, 1.minute.ago, success: 240)
    Jobs::DiscourseApim::Sync.new.execute({})

    expect(ActionMailer::Base.deliveries).to be_empty
    expect(jane.notifications).to be_empty
  end
end
