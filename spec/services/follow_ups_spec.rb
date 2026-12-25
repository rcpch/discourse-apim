# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::FollowUps do
  let(:azure) { FakeAzure.new }

  fab!(:admin) { Fabricate(:admin, email: "sam@team.example") }

  before do
    freeze_time Time.utc(2026, 12, 22, 14, 30)
    set_up_apim
    azure.add_product("premium", approval: true)
    azure.add_account("clinic", email: "it@clinic.example")
    azure.add_account("council", email: "it@council.example", product: "paid")
    azure.add_account("old", email: "it@old.example", product: "paid", scope: "/")
    azure.add_account("made", email: "sam@team.example", product: "by-hand", scope: "/")
    sync
    plan("paid").update!(guide_calls_per_month: 2000)
    plan("premium").update!(guide_calls_per_month: 10_000)
  end

  def plan(id)
    DiscourseApim::Plan.find_by!(azure_id: id)
  end

  def list
    DiscourseApim::FollowUpsSerializer.new(
      described_class.new(admin.guardian),
      scope: admin.guardian,
      root: false,
    ).as_json
  end

  def found(name = :customers)
    list[name].map { |customer| [customer[:key][:reference], customer[:kind]] }
  end

  it "finds customers who keep reaching their limit, and what would suit them" do
    add_calls("free-clinic", 0..29, 8)
    add_blocked("free-clinic", [3, 10], 41)

    customer = list[:customers].sole
    expect(customer).to include(
      kind: "blocked",
      reasons: [
        "82 calls were blocked on 2 days of the last 90, because their limit had been reached. " \
          "The latest was on 19 December. They need about 330 calls a month.",
      ],
      suggestion: "Paid would be enough, as it allows 2,000 a month.",
      email: "it@clinic.example",
    )
    expect(customer[:draft][:title]).to eq("Your API key reached its limit")
    expect(customer[:draft][:body]).to include(
      "82 of your calls to our API were blocked",
      "Our Paid plan allows 2,000. Would you like to move to it?",
    )
  end

  it "forgets that they reached a limit once they're on another plan" do
    add_calls("free-clinic", 0..29, 8)
    add_blocked("free-clinic", [3, 10], 41)
    plan("premium").update!(quota_calls: 300, quota_seconds: 30.days.to_i)
    azure.move_subscription(sid: "free-clinic", product: "premium")
    sync
    expect(found).to be_empty

    freeze_time 5.days.from_now
    add_blocked("free-clinic", 1, 60)
    expect(list[:customers].sole).to include(
      kind: "blocked",
      reasons: [start_with("60 calls were blocked on 1 day of the last 90")],
    )
  end

  describe "without Azure's logs, which say why each call was blocked" do
    before { PluginStore.set("discourse-apim", "logs_problem", "Not allowed") }

    def add_day(days_ago, **counts)
      time = days_ago.days.ago.utc.beginning_of_day
      add_usage(key("free-clinic"), time, hourly: false, **counts)
    end

    it "goes by when they'd used up their limit" do
      add_day(24, success: 200)
      add_day(20, success: 40, blocked: 5)
      add_day(19, success: 10, blocked: 41)
      add_day(3, blocked: 41)

      expect(list[:customers].sole).to include(
        kind: "blocked",
        reasons: [
          "87 calls were blocked on 3 days of the last 90, because their limit had been reached. " \
            "The latest was on 19 December. They need about 340 calls a month.",
        ],
      )
    end

    it "ignores calls that were blocked for another reason" do
      add_day(29, success: 249) # Just before it reset on 27 November
      add_day(24, blocked: 100)
      add_day(20, success: 100, blocked: 100)
      add_calls("paid-council", 1, 100)
      add_usage(key("paid-council"), 2.days.ago.beginning_of_day, hourly: false, blocked: 100)

      expect(found).to be_empty
    end

    it "includes the day it reset, as we don't know which calls came first" do
      key("free-clinic").update!(azure_created_at: Time.utc(2026, 1, 1, 10))
      add_day(30, success: 200)
      add_day(25, success: 50, blocked: 20)

      expect(found).to eq([%w[free-clinic blocked]])
    end
  end

  it "only suggests a plan they could move to, with everything they can use now" do
    add_calls("free-clinic", 0..29, 8)
    add_blocked("free-clinic", 3, 41)
    suggestion = -> { list[:customers].sole[:suggestion] }

    plan("paid").update!(api_ids: ["other"])
    expect(suggestion.call).to start_with("Premium")

    plan("premium").update!(hidden: true)
    expect(suggestion.call).to be_nil
    expect(list[:customers].sole[:draft][:body]).to include("a plan that would suit you")
  end

  it "leaves out customers who only reach the limit of a key they test with" do
    azure.add_account("live", email: "IT+live@clinic.example", product: "by-hand", scope: "/")
    sync
    add_calls("free-clinic", 0..29, 8)
    add_blocked("free-clinic", 3, 41)
    # They might not know about it
    expect(found).to eq([%w[free-clinic blocked]])

    add_calls("by-hand-live", 1, 100)
    expect(found).to be_empty

    key("by-hand-live").update!(guide_calls_per_month: 250)
    expect(found).to eq([%w[free-clinic blocked]])
  end

  it "finds customers over their guide in any of the last few months" do
    add_calls("paid-council", 21, 2100) # 1 December
    expect(list[:customers].sole).to include(
      kind: "over_guide",
      reasons: ["Made 2,100 successful calls in December. Their guide is 2,000 a month."],
      suggestion: "Premium would be enough, as it allows 10,000 a month.",
    )

    add_calls("paid-council", 60, 2500)
    expect(list[:customers].sole[:reasons].sole).to end_with(
      "They've been over in 2 of the last 4 months.",
    )

    key("paid-council").update!(guide_calls_per_month: 3000)
    expect(found).to be_empty
  end

  it "finds customers who were taken off the plan they had, unless that was agreed" do
    add_calls("paid-old", 0..90, 100)
    expect(list[:customers].sole).to include(
      kind: "off_plan",
      reasons: [
        "Made 3,000 successful calls in the last 30 days. Their key was made for Paid, which allows " \
          "2,000 a month, but it's been taken off that plan, so has no limit.",
      ],
    )

    key("paid-old").update!(arrangement: "paying")
    expect(found).to be_empty
  end

  it "asks about busy keys with no limit, apart from the ones to contact" do
    add_calls("by-hand-made", 1, 251)

    expect(found).to be_empty
    expect(found(:unrecorded)).to eq([%w[by-hand-made unrecorded]])

    key("by-hand-made").usages.update_all(success: 250)
    expect(found(:unrecorded)).to be_empty
  end

  it "asks nothing of services that don't limit anyone" do
    DiscourseApim::Plan.update_all(quota_calls: nil, guide_calls_per_month: nil)
    add_calls("by-hand-made", 1, 100_000)

    expect(found(:unrecorded)).to be_empty
  end

  describe "customers who are much busier than usual" do
    before { key("paid-council").update!(guide_calls_per_month: 1_000_000) }

    it "are compared with the busiest of 8 weeks up to a month ago" do
      add_calls("paid-council", [29, 50, 84], 250)
      # So they stay on the list for a while
      add_calls("paid-council", 8..28, 200)
      add_calls("paid-council", 1..3, 249)
      expect(found).to be_empty

      add_calls("paid-council", 7, 3)
      expect(list[:customers].sole).to include(
        kind: "busier",
        reasons: [
          "Made 750 calls in the last 7 days. In the 8 weeks to 23 November, the most they made " \
            "in a week was 250.",
        ],
      )

      # Today isn't over yet
      add_calls("paid-council", 0, 5000)
      expect(list[:customers].sole[:reasons].sole).to start_with("Made 750 calls")
    end

    it "need to have made a lot more calls, and not be new" do
      add_calls("paid-council", 2, 499)
      expect(found).to be_empty

      add_calls("paid-council", 3, 1)
      expect(list[:customers].sole[:reasons].sole).to end_with(
        "after none in the 8 weeks to 23 November.",
      )

      key("paid-council").update!(azure_created_at: 55.days.ago)
      expect(found).to be_empty
    end

    it "can't be found until there's enough to compare with" do
      add_calls("paid-council", 2, 5000)
      PluginStore.set("discourse-apim", "known_from", 80.days.ago.iso8601)

      expect(found).to be_empty
    end
  end

  it "lists each customer once, with whoever matters most first" do
    add_calls("paid-council", 1, 9000)
    add_calls("paid-old", 1, 3000)
    add_calls("free-clinic", 1, 200)
    add_blocked("free-clinic", 1, 5)

    expect(found).to eq(
      [%w[free-clinic blocked], %w[paid-council over_guide], %w[paid-old off_plan]],
    )
    expect(list[:customers].second[:reasons].size).to eq(2)
  end

  it "leaves out your own systems, and keys that don't work any more" do
    add_calls("paid-council", 1, 9000)
    add_calls("paid-old", 1, 9000)
    key("paid-council").update!(arrangement: "ours")
    key("paid-old").update!(state: "suspended")

    expect(found).to be_empty
  end

  it "keeps customers off the list until the day your team chose" do
    add_calls("paid-council", 1, 9000)
    key("paid-council").update!(follow_up_after: Date.new(2027, 1, 10))
    key("paid-council").notes.create!(user: admin, text: "Rang them")
    expect(found).to be_empty
    expect(list[:hidden].sole).to include(hidden_until: Date.new(2027, 1, 10))
    expect(list[:hidden].sole[:note]).to include(text: "Rang them")

    freeze_time Time.utc(2027, 1, 10, 9)
    expect(found).to eq([%w[paid-council over_guide]])
    expect(list[:hidden]).to be_empty
  end

  it "has the latest message a customer's had, as well as your team's latest note" do
    add_calls("paid-council", 1, 9000)
    notes = key("paid-council").notes
    notes.create!(user: admin, text: "Rang them")
    ["Moving to a new address", "Planned maintenance"].each do |text|
      notes.create!(user: admin, text:, topic: Fabricate(:private_message_topic, user: admin))
    end
    expect(list[:customers].sole).to include(
      note: include(text: "Rang them"),
      message: include(text: "Planned maintenance"),
    )

    notes.create!(user: admin, text: "They rang back")
    expect(list[:customers].sole).to include(
      note: include(text: "They rang back"),
      message: include(text: "Planned maintenance"),
    )
  end

  it "knows who to write to, which isn't whoever on your team made the key" do
    azure.add_account("other", email: "alex@team.example", product: "paid")
    sync
    %w[paid-council paid-other].each { |sid| add_calls(sid, 1, 9000) }
    details = -> do
      list[:customers].to_h { |c| [c[:key][:reference], c.values_at(:email, :can_message)] }
    end
    expect(details.call).to eq(
      "paid-council" => ["it@council.example", false],
      "paid-other" => [nil, false],
    )

    key("paid-other").update!(contact: "ops@other.example", user: Fabricate(:user), assigned: true)
    expect(details.call["paid-other"]).to eq(["ops@other.example", true])
  end

  describe "customers who've asked for a different plan" do
    let(:clinic_key) { key("free-clinic") }

    before do
      ann = Fabricate(:user, username: "ann")
      clinic_key.update!(user: ann)
      ask_for_plan(clinic_key, by: ann)
    end

    it "come first, whatever else there is to say about them" do
      add_calls("free-clinic", 0..29, 8)
      add_blocked("free-clinic", 3, 41)

      customer = list[:customers].sole
      expect(customer).to include(
        kind: "asked",
        reasons: [
          "ann asked to move to Paid on 22 December.",
          start_with("41 calls were blocked on 1 day of the last 90"),
        ],
      )
      expect(customer[:draft]).to include(
        title: "Moving your API key to Paid",
        body: include("Thank you for asking to move your API key to our Paid plan."),
      )
    end

    it "are listed even if your team had taken them off for a while" do
      clinic_key.update!(follow_up_after: 1.month.from_now)

      expect(found).to eq([%w[free-clinic asked]])
      expect(list[:hidden]).to be_empty
    end

    it "aren't listed once they've had an answer" do
      clinic_key.reload.plan_request.perform(admin, :decline_apim_plan, { reason: "Not yet" })

      expect(found).to be_empty
    end
  end

  describe "customers who haven't replaced a key by the date your team asked them to" do
    let(:clinic_key) { key("free-clinic") }

    before do
      clinic_key.notices.replacement_due.create!(
        reason: "It's an old one",
        due_on: Date.new(2026, 12, 22),
        user: admin,
        created_at: Time.utc(2026, 11, 30, 9),
      )
    end

    it "are listed from the day after" do
      expect(found).to be_empty

      freeze_time Time.utc(2026, 12, 23, 9)
      expect(list[:customers].sole).to include(
        kind: "not_replaced",
        reasons: [
          "Your team asked them on 30 November to replace their key by 22 December, " \
            "and they haven't.",
        ],
        suggestion: nil,
        draft: {
          title: "Your API key still needs replacing",
          body: include("We asked you to replace your API key by 22 December"),
        },
      )

      clinic_key.update!(replacing_since: 1.week.ago)
      expect(list[:customers].sole[:reasons].sole).to end_with(
        "They have the new key, but haven't turned the old one off.",
      )
    end

    it "aren't listed once they've replaced it, or it's been turned off" do
      freeze_time Time.utc(2026, 12, 23, 9)
      clinic_key.update!(state: "suspended")
      expect(found).to be_empty

      clinic_key.update!(state: "active")
      clinic_key.finish_replacing
      expect(found).to be_empty
    end
  end

  it "adds up calls by what's been agreed" do
    add_calls("free-clinic", 1, 10)
    add_calls("paid-council", 1, 20)
    add_calls("paid-old", 1, 30)
    add_calls("by-hand-made", 40, 99)
    plan("paid").update!(arrangement: "paying")

    expect(list[:agreed]).to eq(
      [
        { id: "paying", keys: 1, calls: 20 },
        { id: "free", keys: 1, calls: 10 },
        { id: "ours", keys: 0, calls: 0 },
        { id: "unknown", keys: 1, calls: 30 },
      ],
    )
  end

  it "waits for Azure's figures" do
    add_calls("paid-council", 1, 9000)
    PluginStore.remove("discourse-apim", "last_synced_at")

    expect(list).to include(ready: false, customers: [])
  end

  describe "customers with more than one key" do
    before do
      azure.add_account("nurse", email: "nurse@clinic.example", created: "2026-12-05T10:00:00Z")
      sync
      add_calls("free-clinic", 0..24, 9)
      add_calls("free-nurse", 0..9, 8)
    end

    it "are listed once, with why we think so" do
      SiteSetting.discourse_apim_compare_callers = true
      add_blocked("free-clinic", 20, 7) # the 2nd
      DiscourseApim::Match.create!(
        key_id: key("free-nurse").id,
        other_key_id: key("free-clinic").id,
        share: 0.87,
      )

      customers = list[:customers]
      expect(customers.pluck(:kind)).to eq(["blocked"])
      expect(customers.sole[:reasons].last).to eq(
        "Looks like the same customer as nurse@clinic.example. Between them they made 305 " \
          "successful calls in the 30 days to 22 December. One key on Free allows 250. Their " \
          "email addresses are all at clinic.example. At least 87% of each one's calls come from " \
          "the same places. The key for nurse@clinic.example was made 3 days after the one for " \
          "it@clinic.example reached its limit.",
      )
      expect(customers.sole[:others].pluck(:reference)).to eq(["free-nurse"])
    end

    it "are listed under a surer reason if there is one" do
      key("free-clinic").update!(plan_azure_id: nil)
      add_calls("free-clinic", 27, 100)

      expect(found).to eq([%w[free-clinic off_plan]])
      expect(list[:customers].sole[:reasons].last).to start_with("Looks like the same customer")
    end

    it "stay off the list, whichever of their keys that was chosen for" do
      expect(found).to eq([%w[free-clinic repeat]])

      key("free-nurse").update!(follow_up_after: 1.month.from_now)
      expect(found).to be_empty
      expect(found(:hidden)).to eq([%w[free-nurse repeat]])
    end
  end
end
