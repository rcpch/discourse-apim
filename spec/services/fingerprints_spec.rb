# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::Fingerprints do
  let(:azure) { FakeAzure.new }

  before do
    set_up_apim
    azure.add_account("jane", email: "jane@example.org")
    azure.add_account("other", email: "other@example.org", product: "paid")
    sync
  end

  def update
    described_class.new.update
  end

  def find(secret)
    DiscourseApim::KeyGuard.find(secret)[secret]
  end

  it "recognises both of a customer's keys without keeping them" do
    update

    %w[primary secondary].each do |slot|
      expect(find(azure.secret("free-jane", slot))).to eq(key("free-jane"))
    end
    expect(find(azure.secret("paid-other"))).to eq(key("paid-other"))
    expect(key("free-jane").attributes.to_s).not_to include(azure.secret("free-jane"))
  end

  it "looks again every day, in case it was replaced in Azure" do
    update
    old = azure.secret("free-jane")
    azure.replace_key(sid: "free-jane", slot: "primary")
    update
    expect(find(old)).to eq(key("free-jane"))

    freeze_time 25.hours.from_now
    update
    expect(find(old)).to be_nil
    expect(find(azure.secret("free-jane"))).to eq(key("free-jane"))
  end

  it "does the same for the key that Azure makes for every service" do
    update
    old = azure.secret("master")
    azure.replace_key(sid: "master", slot: "primary")
    update
    expect(find(old)).to be_a(DiscourseApim::BuiltInKey)

    freeze_time 25.hours.from_now
    update
    expect(find(old)).to be_nil
    expect(find(azure.secret("master"))).to be_a(DiscourseApim::BuiltInKey)
  end

  it "carries on when one has gone, but gives up if Azure isn't working" do
    azure.stubs(:show_api_keys).raises(DiscourseApim::AzureApim::Error.new("gone"))
    azure
      .stubs(:show_api_keys)
      .with(sid: "paid-other")
      .returns("primaryKey" => "a" * 32, "secondaryKey" => "b" * 32)
    update
    expect(find("a" * 32)).to eq(key("paid-other"))

    5.times { |i| azure.add_account("new#{i}", email: "new#{i}@example.org") }
    sync
    azure
      .expects(:show_api_keys)
      .times(described_class::MOST_FAILURES)
      .raises(DiscourseApim::AzureApim::Error.new("Azure is down"))
    update
  end

  it "takes no notice of ones that have just been deleted, however many there are" do
    5.times { |i| azure.add_account("new#{i}", email: "new#{i}@example.org") }
    sync
    azure.subscriptions.select! { |sid, _| sid == "free-jane" }

    expect(described_class.new.update).to eq(true)
    expect(find(azure.secret("free-jane"))).to eq(key("free-jane"))
  end

  describe "#update_all" do
    subject(:update_all) { described_class.new.update_all }

    before { stub_const(described_class, "AT_ONCE", 1) { update } }

    it "reads every key that hasn't been lately, however many there are" do
      freeze_time 11.minutes.from_now
      azure.replace_key(sid: "free-jane", slot: "primary")
      azure.replace_key(sid: "paid-other", slot: "primary")

      expect { expect(update_all).to eq(true) }.to change {
        described_class.all_checked_lately?
      }.from(false).to(true)
      expect(find(azure.secret("free-jane"))).to eq(key("free-jane"))
      expect(find(azure.secret("paid-other"))).to eq(key("paid-other"))

      freeze_time 11.minutes.from_now
      expect(described_class).not_to be_all_checked_lately
    end

    it "says if it couldn't read one of them" do
      azure.stubs(:show_api_keys).raises(DiscourseApim::AzureApim::Error.new("Timed out"))

      expect(update_all).to eq(false)
      expect(described_class).not_to be_all_checked_lately
    end
  end

  it "starts again if the site's own secret changes" do
    update
    GlobalSetting.stubs(:safe_secret_key_base).returns("another server's")
    expect(find(azure.secret("free-jane"))).to be_nil

    update
    expect(find(azure.secret("free-jane"))).to eq(key("free-jane"))
    expect(find(azure.secret("master"))).to be_present
  end
end
