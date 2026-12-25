# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::Match do
  let(:azure) { FakeAzure.new }

  before do
    freeze_time Time.utc(2026, 12, 22, 14, 30)
    set_up_apim
    %w[a b c].each { |id| azure.add_account(id, email: "#{id}@#{id}.example") }
    azure.match("free-a", "free-b", share: 0.8)
    azure.match("free-a", "deleted")
    sync
  end

  def matches
    described_class.pluck(:key_id, :other_key_id, :share)
  end

  it "asks Azure once a day, and only keeps what it says each time" do
    expect(described_class.update_from_azure).to eq(true)
    expect(matches).to eq([[key("free-a").id, key("free-b").id, 0.8]])

    azure.matching_keys(from: nil).clear
    freeze_time 23.hours.from_now
    expect(described_class.update_from_azure).to eq(false)
    expect(matches.size).to eq(1)

    freeze_time 1.hour.from_now
    expect(described_class.update_from_azure).to eq(true)
    expect(matches).to be_empty
  end

  it "keeps what it has if Azure can't, and leaves it until tomorrow" do
    described_class.update_from_azure
    freeze_time 1.day.from_now
    azure.expects(:matching_keys).once.raises(DiscourseApim::AzureApim::Error.new("Too busy"))

    2.times { expect(described_class.update_from_azure).to eq(false) }
    expect(matches.size).to eq(1)
  end

  it "is only part of the regular update while a site has it turned on" do
    azure.expects(:matching_keys).never
    Jobs::DiscourseApim::Sync.new.execute({})
    expect(matches).to be_empty

    azure.unstub(:matching_keys)
    SiteSetting.discourse_apim_compare_callers = true
    Jobs::DiscourseApim::Sync.new.execute({})
    expect(matches.size).to eq(1)

    SiteSetting.discourse_apim_compare_callers = false
    Jobs::DiscourseApim::Sync.new.execute({})
    expect(matches).to be_empty

    SiteSetting.discourse_apim_compare_callers = true
    Jobs::DiscourseApim::Sync.new.execute({})
    expect(matches.size).to eq(1)
  end
end
