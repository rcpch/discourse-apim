# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::CustomerHealth do
  let(:azure) { FakeAzure.new }

  fab!(:admin) { Fabricate(:admin, email: "sam@team.example") }

  before do
    freeze_time Time.utc(2026, 12, 22, 14, 30)
    set_up_apim
    azure.first_logged_call = Time.utc(2024, 6, 1)
    azure.add_account("clinic", email: "it@clinic.example")
    azure.add_account("council", email: "it@council.example", product: "paid")
    sync
    plan("paid").update!(guide_calls_per_month: 2000)
  end

  def plan(id)
    DiscourseApim::Plan.find_by!(azure_id: id)
  end

  def add_key(name, email, **details)
    azure.add_account(name, email: email, **details)
    sync
  end

  def report
    DiscourseApim::CustomerHealthSerializer.new(
      described_class.new(admin.guardian),
      scope: admin.guardian,
      root: false,
    ).as_json
  end

  def organisations
    report[:organisations].index_by { |organisation| organisation[:name] }
  end

  def clinic
    organisations["clinic.example"]
  end

  def council
    organisations["council.example"]
  end

  def steps(organisation)
    organisation[:steps].to_h { |step| [step[:title], step[:reasons]] }
  end

  it "has a line for each organisation that's used its key, with the most calls first" do
    add_key("unused", "it@unused.example")
    add_calls("free-clinic", [0, 40, 364], 10)
    add_calls("free-clinic", [365, 500, 729, 730], 5)
    add_calls("paid-council", 100, 300)

    expect(report).to include(ready: true, known_from: nil, unused: 1)
    expect(report[:organisations].map { |o| o.values_at(:name, :calls, :previous_calls) }).to eq(
      [["council.example", 300, 0], ["clinic.example", 30, 15]],
    )
    expect(report[:months].values_at(0, -1)).to eq([Date.new(2025, 12, 1), Date.new(2026, 12, 1)])
    expect(clinic[:months]).to eq([15, *[0] * 10, 10, 10])
    expect(clinic).to include(contact: "it@clinic.example", plan_agreed: "free")
  end

  it "says when Azure's figures start, if that's less than a year ago" do
    add_calls("free-clinic", [0, 40], 10)
    PluginStore.set("discourse-apim", "known_from", Time.utc(2026, 11, 5).iso8601)

    expect(report).to include(known_from: Date.new(2026, 11, 5))
    expect(clinic).to include(previous_calls: nil, months: [*[nil] * 11, 10, 10])
  end

  it "waits for Azure's figures" do
    add_calls("free-clinic", 0, 10)
    PluginStore.remove("discourse-apim", "last_synced_at")

    expect(report).to include(ready: false, organisations: [])
  end

  it "adds up all of an organisation's keys, and names the ones they use" do
    add_key("ward", "ward@clinic.example", product: "paid")
    add_key("spare", "spare@clinic.example")
    add_key("old", "old@clinic.example")
    add_calls("free-clinic", 1, 10)
    add_calls("paid-ward", 1, 20)
    add_calls("free-old", 1, 40)
    key("free-old").update!(state: "cancelled")
    key("free-clinic").update!(purpose: "Testing")
    key("paid-ward").update!(purpose: "Our patient record")

    expect(clinic).to include(calls: 70, purposes: ["Our patient record", "Testing"])
    expect(clinic[:keys].map { |key| key.values_at(:reference, :title) }).to eq(
      [%w[paid-ward ward@clinic.example], %w[free-clinic it@clinic.example]],
    )

    # Two can have the same name
    [key("free-clinic"), key("paid-ward")].each { |key| key.update!(user: admin, assigned: true) }
    name = DiscourseApim.owner_name(admin)
    expect(organisations.values.sole[:keys].pluck(:title)).to eq(
      ["#{name} (Paid)", "#{name} (Free)"],
    )
  end

  it "leaves out your own systems, and organisations without a key that works" do
    add_calls("free-clinic", 1, 10)
    add_calls("paid-council", 1, 10)
    key("free-clinic").update!(arrangement: "ours")
    azure.subscriptions["paid-council"]["properties"]["state"] = "suspended"
    sync
    expect(report).to include(organisations: [], unused: 0)

    # They have another now, but haven't used it
    add_key("council2", "it@council.example")
    expect(council[:keys].sole).to include(reference: "free-council2")
    expect(council).to include(calls: 10, plan_agreed: "free", steps: [])
    expect(report[:unused]).to eq(0)
  end

  it "says they're paying if any of their keys is paid for" do
    add_key("ward", "ward@clinic.example", product: "paid")
    add_calls("free-clinic", 1, 10)
    expect(clinic).to include(arrangement: nil, plan_agreed: "free")

    key("paid-ward").update!(arrangement: "paying")
    expect(clinic).to include(arrangement: "paying")
  end

  describe "how close they've come to their limit" do
    it "is the most they've used in any month if it's a guide" do
      add_calls("paid-council", 0, 100)
      add_calls("paid-council", [30, 40], 700) # November
      add_calls("paid-council", 120, 9000) # August
      expect(council[:limit]).to have_attributes(used: 1400, limit: 2000, enforced: false)
      expect(report[:limits_from]).to eq(Date.new(2026, 9, 1))

      add_calls("paid-council", 21, 2500) # 1 December
      expect(council[:limit]).to have_attributes(used: 2600)
    end

    it "is the most they've used before Azure reset it if that's enforced" do
      # It resets every 30 days, and the last time was 27 November
      add_calls("free-clinic", [24, 25], 60)
      add_calls("free-clinic", [26, 54], 90)
      expect(clinic[:limit]).to have_attributes(used: 180, limit: 250, enforced: true)

      # Azure stops counting there, even if its reports are slightly ahead
      add_calls("free-clinic", 27, 80)
      expect(clinic[:limit]).to have_attributes(used: 250)
    end

    it "leaves out what they used on another plan" do
      add_calls("paid-council", [10, 50], 1500)
      add_calls("paid-council", 5, 300)
      key("paid-council").update!(plan_changed_at: 7.days.ago)
      expect(council[:limit]).to have_attributes(used: 300, limit: 2000)
    end

    it "is for whichever key came closest, if the one they use most has a limit" do
      add_key("ward", "ward@clinic.example")
      add_calls("free-clinic", 1, 100)
      add_calls("free-ward", 40, 200)
      expect(clinic[:limit]).to have_attributes(used: 200)

      add_key("live", "live@clinic.example", product: "by-hand", scope: "/")
      add_calls("by-hand-live", 1, 5000)
      expect(clinic[:limit]).to be_nil
    end
  end

  describe "what to do next" do
    it "is why your team might want to contact them, and which plan would be enough" do
      add_calls("free-clinic", 0..29, 8)
      add_blocked("free-clinic", [3, 10], 41)
      add_calls("paid-council", 1, 10)
      plan("paid").update!(arrangement: "paying")

      expect(report[:to_contact]).to eq(1)
      expect(steps(council)).to be_empty
      expect(steps(clinic)).to eq(
        "Offer a bigger plan" => [
          "82 calls were blocked on 2 days of the last 90, because their limit had been reached. " \
            "The latest was on 19 December. They need about 330 calls a month. Paid would be " \
            "enough, as it allows 2,000 a month.",
        ],
      )
    end

    it "is to answer them, if they've asked for a different plan" do
      ann = Fabricate(:user, username: "ann", email: "ann@clinic.example")
      add_calls("free-clinic", 1, 10)
      key("free-clinic").update!(user: ann)
      ask_for_plan(key("free-clinic"), by: ann)

      expect(steps(clinic)).to eq(
        "Answer their request" => ["ann asked to move to Paid on 22 December."],
      )
    end

    it "says which key it's about if they have several" do
      add_key("ward", "ward@council.example", product: "paid")
      add_calls("paid-council", 1, 3000)
      add_calls("paid-ward", 1, 2500)

      expect(steps(council)).to eq(
        "Talk about a bigger plan" => [
          "it@council.example: Made 3,000 successful calls in December. Their guide is 2,000 a month.",
          "ward@council.example: Made 2,500 successful calls in December. Their guide is 2,000 a month.",
        ],
      )
    end

    it "is to find out what they've agreed to, if nobody's said" do
      add_calls("paid-council", [1, 40], 100)
      add_calls("free-clinic", 1, 100)
      expect(steps(clinic)).to be_empty
      expect(steps(council)).to eq(
        "Find out what they've agreed to" => ["Made 100 successful calls in the last 30 days."],
      )

      key("paid-council").update!(arrangement: "paying")
      expect(steps(council)).to be_empty
    end

    it "is to ask if they still need it, unless it was free" do
      add_calls("paid-council", 40, 100)
      add_calls("free-clinic", 40, 100)
      DiscourseApim::Key.update_all(last_called_at: 40.days.ago)
      expect(steps(clinic)).to be_empty
      expect(steps(council)).to eq("Ask if they still need it" => ["No calls since 12 November."])

      # Only on some days
      add_calls("paid-council", 1, 1)
      expect(steps(council).keys).to eq(["Find out what they've agreed to"])
    end

    it "is to check on anyone who's gone quiet, or having trouble" do
      key("paid-council").update!(arrangement: "paying")
      add_calls("paid-council", 1..29, 10)
      day = 1.day.ago.utc.beginning_of_day
      add_usage(key("paid-council"), 30.days.ago.beginning_of_day, hourly: false, other: 1000)
      expect(steps(council)).to be_empty

      key("paid-council").alerts.create!(
        kind: "quiet",
        period: "today",
        details: {
          "since" => Time.utc(2026, 12, 21, 9).iso8601,
        },
      )
      key("paid-council").usages.daily.find_by!(starts_at: day).update!(other: 90, failed: 10)
      problem = { key: key("paid-council"), starts_at: day, last_at: day, reason: "" }
      DiscourseApim::CallError.create!(**problem, code: 422, calls: 90)
      DiscourseApim::CallError.create!(**problem, code: 500, calls: 10)
      DiscourseApim::CallError.create!(**problem, code: 0, calls: 500)

      expect(steps(council)).to eq(
        "Check that everything's all right" => ["No calls since 21 December, which is unusual."],
        "Offer to help" => [
          "26% of calls in the last 30 days were rejected. The most common reason was " \
            "'#{I18n.t("discourse_apim.causes.invalid.title")}'.",
        ],
      )

      # Azure's reports don't say why
      DiscourseApim::CallError.delete_all
      expect(steps(council)["Offer to help"]).to eq(
        ["26% of calls in the last 30 days were rejected."],
      )
    end

    it "only asks one thing of someone who's been quiet for a month" do
      add_calls("paid-council", 30..60, 10)
      key("paid-council").update!(last_called_at: 30.days.ago)
      key("paid-council").alerts.create!(
        kind: "quiet",
        period: "then",
        details: {
          "since" => 30.days.ago.iso8601,
        },
      )

      expect(steps(council)).to eq("Ask if they still need it" => ["No calls since 22 November."])
    end

    it "is to decide what to do, if they've been asked and the date they were given has gone" do
      add_calls("free-clinic", 100, 10)
      key("free-clinic").update!(last_called_at: 100.days.ago)
      idle_check = ask_if_needed(key("free-clinic"), by: admin, due_on: Date.new(2026, 12, 21))

      expect(steps(clinic)).to eq(
        "Turn off their key, or ask them again" => [
          "Your team asked on 22 December if they still need it, and they hadn't answered by 21 December.",
        ],
      )

      idle_check.resolve("kept")
      expect(steps(clinic)).to be_empty
    end

    it "isn't to ask if they still need it if they've been asked, unless it's been a year" do
      add_calls("paid-council", 100, 10)
      key("paid-council").update!(last_called_at: 100.days.ago)
      idle_check = ask_if_needed(key("paid-council"), by: admin)
      expect(steps(council)).to be_empty

      idle_check.resolve("kept")
      expect(steps(council)).to be_empty

      idle_check.update!(resolved_at: 366.days.ago)
      expect(steps(council).keys).to eq(["Ask if they still need it"])
    end

    it "leaves out anyone your team has taken off the list of who to contact" do
      add_calls("paid-council", 1, 3000)
      key("paid-council").update!(follow_up_after: Date.new(2027, 1, 10))
      notes = key("paid-council").notes
      notes.create!(user: admin, text: "Rang them")
      # Lots of customers get the same one, so it says nothing about how this one's doing
      notes.create!(user: admin, text: "Maintenance", topic: Fabricate(:private_message_topic))

      expect(council).to include(steps: [], hidden_until: Date.new(2027, 1, 10))
      expect(council[:note]).to include(text: "Rang them")
    end
  end

  it "has the same in a spreadsheet, with a column for each month" do
    add_key("ward", "ward@council.example", product: "paid")
    add_calls("paid-council", 1, 2500)
    add_calls("paid-ward", 40, 50)
    add_calls("paid-ward", 400, 5)
    key("paid-council").update!(purpose: "Our patient record", organisation: "Eastvale Council")
    key("paid-council").notes.create!(user: admin, text: "Rang them")

    header, *rows = described_class.new(admin.guardian).csv_rows
    expect(header.size).to eq(25)
    expect(header.zip(rows.sole).to_h).to include(
      "Organisation" => "Eastvale Council",
      "Contact email" => "it@council.example",
      "Used for" => "Our patient record",
      "Agreed" => "Not known",
      "Plan or API" => "Paid",
      "Successful calls, last 12 months" => 2550,
      "Successful calls, the 12 months before" => 5,
      "December 2025" => 0,
      "November 2026" => 50,
      "December 2026 so far" => 2500,
      "Limit" => 2000,
      "Most used of limit" => 2500,
      "What to do next" => "Talk about a bigger plan",
      "Latest note" => "Rang them",
    )
  end
end
