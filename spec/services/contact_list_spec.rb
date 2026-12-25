# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::ContactList do
  subject(:contacts) { described_class.new(DiscourseApim::Key.ids, acting_user.guardian) }

  fab!(:admin) { Fabricate(:admin, email: "sam@team.example") }
  fab!(:analyst) { Fabricate(:user, email: "alex@team.example") }
  fab!(:team) { Fabricate(:group, users: [analyst]) }
  fab!(:jo) { Fabricate(:user, name: "Jo Lee", email: "jo@clinic.example") }
  fab!(:kim, :user)
  fab!(:ward) do
    Fabricate(
      :group,
      full_name: "Eastvale Ward",
      messageable_level: Group::ALIAS_LEVELS[:everyone],
      users: [kim],
    )
  end

  let(:acting_user) { admin }
  let(:azure) { FakeAzure.new }
  let(:clinic_key) { key("free-clinic") }
  let(:ward_key) { key("free-ward") }
  let(:council_key) { key("free-council") }

  before do
    set_up_apim
    SiteSetting.discourse_apim_dashboard_groups = team.id.to_s
    azure.add_account("clinic", email: jo.email)
    azure.add_account("ward", email: "it@ward.example")
    azure.add_account("council", email: "it@council.example")
    sync
    ward_key.update!(group: ward)
  end

  describe "#addressees" do
    it "has each person or group once, with all of their keys" do
      council_key.update!(user: jo)

      expect(contacts.addressees).to contain_exactly(
        have_attributes(owner: jo, keys: contain_exactly(clinic_key, council_key)),
        have_attributes(owner: ward, keys: [ward_key]),
      )
    end

    it "is in order of name, whatever capital letters they have" do
      council_key.update!(user: Fabricate(:user, name: "amy Jones"))

      expect(contacts.addressees.map(&:customer)).to eq(["amy Jones", "Eastvale Ward", "Jo Lee"])
    end

    it "has someone's keys with their group's, as they'll see its message" do
      ward.add(jo)

      expect(contacts.addressees.sole).to have_attributes(
        owner: ward,
        keys: contain_exactly(clinic_key, ward_key),
      )
    end

    it "leaves out a group that nobody can message, but not the people in it" do
      ward.add(jo)
      ward.update!(messageable_level: Group::ALIAS_LEVELS[:nobody])

      expect(contacts.addressees.sole).to have_attributes(owner: jo, keys: [clinic_key])
    end

    it "leaves out keys that are your own" do
      clinic_key.update!(arrangement: "ours")

      expect(contacts.addressees.map(&:owner)).to contain_exactly(ward)
    end

    it "leaves out your own team, and groups with nobody else in them" do
      clinic_key.update!(user: analyst)
      ward.remove(kim)
      ward.add(analyst)

      expect(contacts.addressees).to be_empty
    end

    context "when they can't message customers" do
      let(:acting_user) { analyst }

      it "has nobody" do
        expect(contacts.addressees).to be_empty
      end
    end
  end

  describe "#emails" do
    it "is for customers who don't have an account, or can't be messaged" do
      ward.update!(messageable_level: Group::ALIAS_LEVELS[:nobody])

      expect(contacts.emails).to eq(%w[it@council.example it@ward.example])
    end

    it "has the customer while someone on your team looks after their key" do
      council_key.update!(user: analyst)

      expect(contacts.emails).to eq(["it@council.example"])
    end

    it "has each address once, whatever capital letters it has" do
      clinic_key.update!(user: nil, contact: "IT@Council.example")

      expect(contacts.emails).to eq(["it@council.example"])
    end

    it "has whoever your team has said to write to instead" do
      council_key.update!(contact: "pat@council.example")

      expect(contacts.emails).to eq(["pat@council.example"])
    end

    it "leaves out whoever on your team made the key, unless you've said to write to them" do
      council_key.update!(azure_user_email: "chris@team.example")
      ward_key.update!(group: nil, contact: "chris@team.example")

      expect(contacts.emails).to eq(["chris@team.example"])

      ward_key.update!(contact: nil)
      expect(described_class.new([council_key.id], admin.guardian).emails).to be_empty
    end

    it "has whoever's been invited to have a key that your team made" do
      council_key.update!(azure_user_email: "chris@team.example")
      council_key.wait_for("pat@council.example", invited_by: admin)

      expect(contacts.emails).to eq(["pat@council.example"])
    end

    it "leaves out anyone who'll see a message, even if another key has their address" do
      council_key.update!(contact: "Jo@clinic.example")
      DiscourseApim::Key.create!(azure_id: "spare", state: "active", contact: kim.email)

      expect(contacts.emails).to be_empty
    end

    context "when they can't message customers" do
      let(:acting_user) { analyst }

      it "has everyone's address" do
        expect(contacts.emails).to eq(%w[it@council.example it@ward.example jo@clinic.example])
      end
    end
  end

  describe "#unreachable" do
    it "leaves out anyone who can be messaged or emailed" do
      expect(contacts.unreachable).to be_empty
    end

    it "has everyone else once, in order of name" do
      clinic_key.update!(user: nil, group: ward)
      council_key.update!(display_name: "amber valley Council")
      ward.update!(messageable_level: Group::ALIAS_LEVELS[:nobody])
      DiscourseApim::Key.update_all(azure_user_email: "chris@team.example")

      expect(contacts.unreachable).to eq(["amber valley Council", "Eastvale Ward"])
    end
  end
end
