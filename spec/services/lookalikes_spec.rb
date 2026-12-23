# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::Lookalikes do
  let(:azure) { FakeAzure.new }

  fab!(:admin) { Fabricate(:admin, email: "sam@team.example") }

  before do
    freeze_time Time.utc(2026, 12, 22, 14, 30)
    set_up_apim
    have_keys("a" => "ann@clinic.example", "b" => "bob@hospital.example")
    add_calls("free-a", 0..19, 10)
    add_calls("free-b", 0..19, 9)
  end

  def have_keys(emails)
    emails.each { |id, email| azure.add_account(id, email: email, last_name: id) }
    sync
  end

  def match(sid, other, share)
    DiscourseApim::Match.create!(key_id: key(sid).id, other_key_id: key(other).id, share: share)
  end

  def customers
    described_class.new(DiscourseApim::Key.all.to_a).customers
  end

  def linked
    customers.map { |customer| customer.keys.map(&:azure_id) }
  end

  it "links keys whose calls come from the same places, if that's turned on" do
    match("free-b", "free-a", 0.6)
    expect(customers).to be_empty

    SiteSetting.discourse_apim_compare_callers = true
    expect(customers.sole).to have_attributes(
      keys: [key("free-a"), key("free-b")],
      calls: 380,
      until: Date.new(2026, 12, 22),
      share: 0.6,
      email: nil,
      domain: nil,
    )
  end

  it "links keys with the same mailbox, however it's written" do
    have_keys("a" => "ann.smith@gmail.com", "b" => "annsmith+2@gmail.com")
    expect(customers.sole.email).to eq("annsmith@gmail.com")
  end

  it "links keys from the same organisation, but not the same email provider" do
    have_keys("b" => "bob@clinic.example")
    expect(customers.sole.domain).to eq("clinic.example")

    SiteSetting.discourse_apim_shared_email_domains += "|clinic.example"
    expect(customers).to be_empty
  end

  it "links keys with the same person's name or owner" do
    %w[a b].each { |id| azure.users[id]["properties"].merge!("lastName" => "Lee") }
    sync
    expect(customers.sole.name).to eq("x lee")

    azure.users["b"]["properties"]["lastName"] = "Kay"
    sync
    group = Fabricate(:group)
    %w[free-a free-b].each { |sid| key(sid).update!(group: group, assigned: true) }
    expect(customers.sole).to have_attributes(owner: group, name: nil)
  end

  it "says so when they're only linked through each other" do
    have_keys("c" => "cat@hospital.example")
    add_calls("free-c", 0..19, 8)
    match("free-a", "free-b", 0.9)
    SiteSetting.discourse_apim_compare_callers = true

    expect(customers.sole).to have_attributes(
      keys: [key("free-a"), key("free-b"), key("free-c")],
      calls: 540,
      share: nil,
      domain: nil,
    )
  end

  it "lets colleagues have a key each" do
    have_keys("b" => "bob@clinic.example")

    # One key would have been enough
    key("free-b").usages.update_all(success: 2)
    expect(customers).to be_empty

    # and nobody needs a second key for this
    key("free-a").usages.update_all(success: 13)
    key("free-b").usages.where("starts_at < ?", 12.days.ago).delete_all
    key("free-b").usages.update_all(success: 1)
    expect(customers).to be_empty

    key("free-b").usages.update_all(success: 3)
    expect(linked).to eq([%w[free-a free-b]])
  end

  it "goes by the busiest 30 days of the last year" do
    have_keys("b" => "bob@clinic.example")
    DiscourseApim::Usage.delete_all
    add_calls("free-a", 100..128, 5)
    add_calls("free-b", 100..128, 5)
    add_calls("free-a", 60..70, 1)
    expect(customers.sole).to have_attributes(calls: 290, until: 100.days.ago.to_date)

    freeze_time 270.days.from_now
    expect(customers).to be_empty
  end

  it "ignores keys your team made, as they can be for lots of customers" do
    have_keys("a" => "sam@team.example", "b" => "alex@team.example")
    %w[a b].each { |id| azure.users[id]["properties"]["lastName"] = "Lee" }
    sync
    %w[free-a free-b].each { |sid| key(sid).update!(user: admin, assigned: true) }
    expect(customers).to be_empty

    # Unless their calls show they're for the same one
    match("free-a", "free-b", 0.9)
    SiteSetting.discourse_apim_compare_callers = true
    expect(linked).to eq([%w[free-a free-b]])
  end

  it "ignores keys that are paid for, or your own" do
    have_keys("b" => "bob@clinic.example")

    %w[paying ours].each do |arrangement|
      key("free-b").update!(arrangement: arrangement)
      expect(customers).to be_empty
    end
  end

  it "includes keys that have been taken off the plan, if nobody's said what they're for" do
    have_keys("b" => "bob@clinic.example")
    azure.subscriptions["free-b"]["properties"]["scope"] = "/"
    sync
    expect(key("free-b").plan).to be_nil
    expect(linked).to eq([%w[free-a free-b]])

    key("free-b").update!(guide_calls_per_month: 9000)
    expect(customers).to be_empty
  end

  it "notices a key that was made soon after another reached its limit" do
    have_keys("b" => "bob@clinic.example")
    created = ->(sid, time) { key(sid).update!(azure_created_at: time) }
    created.call("free-a", 200.days.ago)
    created.call("free-b", 25.days.ago)
    expect(customers.sole.made_after).to be_nil

    add_blocked("free-a", [40, 28, 26, 3], 1)
    expect(customers.sole.made_after).to eq([key("free-b"), key("free-a"), 3])

    created.call("free-b", 10.days.ago)
    expect(customers.sole.made_after).to be_nil
  end
end
