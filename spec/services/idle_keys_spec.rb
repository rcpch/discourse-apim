# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::IdleKeys do
  subject(:idle_keys) { described_class.new(DiscourseApim::Key.order(:id)) }

  fab!(:admin) { Fabricate(:admin, email: "sam@team.example") }
  fab!(:jo) { Fabricate(:user, username: "jolee", email: "jo@clinic.example") }
  fab!(:ward) { Fabricate(:group, name: "ward", users: [Fabricate(:user)]) }

  let(:azure) { FakeAzure.new }
  let(:clinic_key) { key("free-clinic") }
  let(:ward_key) { key("free-ward") }

  before do
    freeze_time Time.utc(2026, 12, 25, 14, 30)
    set_up_apim
    azure.first_logged_call = Time.utc(2025, 6, 1)
    azure.add_account("clinic", email: "it@clinic.example", created: "2026-03-01T09:00:00Z")
    azure.add_account("ward", email: "it@ward.example", created: "2026-03-01T09:00:00Z")
    sync
  end

  describe "#unused_since" do
    def unused_since
      idle_keys.unused_since(clinic_key.reload)
    end

    it "is the last time that somebody used it" do
      clinic_key.update!(last_called_at: 91.days.ago)

      expect(unused_since).to eq_time(91.days.ago)
    end

    it "is when it was made if nobody has" do
      expect(unused_since).to eq_time(Time.utc(2026, 3, 1, 9))
    end

    it "is when Azure's figures start if it's older than those" do
      clinic_key.update!(azure_created_at: Time.utc(2020, 1, 1))

      expect(unused_since).to eq_time(Time.utc(2025, 6, 1))
    end

    it "is nil if it's been used or made in the last 90 days" do
      clinic_key.update!(last_called_at: 89.days.ago)
      expect(unused_since).to be_nil

      clinic_key.update!(last_called_at: nil, azure_created_at: 89.days.ago)
      expect(unused_since).to be_nil
    end

    it "is nil if there aren't any figures from Azure yet" do
      PluginStore.remove("discourse-apim", "known_from")

      expect(unused_since).to be_nil
    end

    it "is nil if it's one of your own, or doesn't work" do
      clinic_key.update!(arrangement: "ours")
      expect(unused_since).to be_nil

      clinic_key.update!(arrangement: nil, state: "suspended")
      expect(unused_since).to be_nil
    end

    it "is nil if you've already asked, until a year after they've said they need it" do
      idle_check = ask_if_needed(clinic_key, by: admin)
      expect(unused_since).to be_nil

      idle_check.resolve("kept")
      expect(unused_since).to be_nil

      freeze_time 366.days.from_now
      expect(unused_since).to be_present
    end
  end

  describe "#contact_for" do
    it "is whoever has it here" do
      clinic_key.update!(user: jo)
      ward_key.update!(group: ward)

      expect(idle_keys.contact_for(clinic_key)).to eq("@jolee")
      expect(idle_keys.contact_for(ward_key)).to eq("@ward")
    end

    it "is an email address if nobody does, or only your team can see it" do
      ward_key.update!(user: admin)

      expect(idle_keys.contact_for(clinic_key)).to eq("it@clinic.example")
      expect(idle_keys.contact_for(ward_key)).to eq("it@ward.example")
    end

    it "is whoever your team has said to write to, if they've said" do
      clinic_key.update!(contact: "Pat@clinic.example")

      expect(idle_keys.contact_for(clinic_key)).to eq("pat@clinic.example")
    end

    it "is nil if we only know which colleague made it" do
      clinic_key.update!(azure_user_email: "chris@team.example")

      expect(idle_keys.contact_for(clinic_key)).to be_nil
    end
  end

  describe "#holders" do
    before do
      %w[clinic ward].each do |name|
        azure.add_account("#{name}-test", email: "IT@#{name.capitalize}.example")
      end
      sync
      [ward_key, key("free-ward-test")].each { |key| key.update!(group: ward) }
    end

    it "has each person or group once, with all of the keys that they aren't using" do
      expect(idle_keys.holders).to contain_exactly(
        have_attributes(
          owner: nil,
          email: "it@clinic.example",
          keys: [clinic_key, key("free-clinic-test")],
        ),
        have_attributes(owner: ward, email: nil, keys: [ward_key, key("free-ward-test")]),
      )
    end

    it "leaves out keys that somebody's using, or with nobody to ask" do
      ward_key.update!(last_called_at: 1.day.ago)
      DiscourseApim::Key.where(group: nil).update_all(azure_user_email: "chris@team.example")

      expect(idle_keys.holders.sole).to have_attributes(owner: ward, keys: [key("free-ward-test")])
    end
  end
end
