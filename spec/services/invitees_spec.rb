# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::Invitees do
  subject(:invitees) { described_class.new(DiscourseApim::Key.all) }

  fab!(:admin) { Fabricate(:admin, email: "sam@team.example") }

  let(:azure) { FakeAzure.new }
  let(:clinic_key) { key("free-clinic") }
  let(:ward_key) { key("free-ward") }

  before do
    set_up_apim
    %w[clinic ward].each { |name| azure.add_account(name, email: "it@#{name}.example") }
    sync
  end

  describe "#waiting?" do
    fab!(:invite) { Fabricate(:invite, email: "jo@clinic.example") }

    before { clinic_key.wait_for(invite.email, invited_by: invite.invited_by) }

    it "is only true for a key that someone's been invited to have" do
      expect(invitees).to be_waiting(clinic_key)
      expect(invitees).not_to be_waiting(ward_key)
    end

    it "isn't true once the invitation has run out" do
      invite.update!(expires_at: 1.day.ago)

      expect(invitees).not_to be_waiting(clinic_key)
    end
  end

  describe "#email_for" do
    it "is the address in Azure if nobody owns the key" do
      expect(invitees.email_for(clinic_key)).to eq("it@clinic.example")
    end

    it "is whoever your team has said to contact instead" do
      clinic_key.update!(contact: "Jo@Clinic.example")

      expect(invitees.email_for(clinic_key)).to eq("jo@clinic.example")
    end

    it "is still the customer while someone on your team looks after the key" do
      clinic_key.update!(user: admin)

      expect(invitees.email_for(clinic_key)).to eq("it@clinic.example")
    end

    it "is nobody if a customer or a group already has the key" do
      clinic_key.update!(user: Fabricate(:user))
      ward_key.update!(group: Fabricate(:group, users: [admin]))

      expect(invitees.email_for(clinic_key)).to be_nil
      expect(invitees.email_for(ward_key)).to be_nil
    end

    it "is nobody if we only know which colleague made the key, unless there's a contact" do
      [clinic_key, ward_key].each { |key| key.update!(azure_user_email: "chris@team.example") }
      ward_key.update!(contact: "jo@ward.example")

      expect(invitees.email_for(clinic_key)).to be_nil
      expect(invitees.email_for(ward_key)).to eq("jo@ward.example")
    end

    it "is nobody if the key is suspended, or is one of your own" do
      clinic_key.update!(state: "suspended")
      ward_key.update!(arrangement: "ours")

      expect(invitees.email_for(clinic_key)).to be_nil
      expect(invitees.email_for(ward_key)).to be_nil
    end

    it "is nobody if they have an account, whichever of its addresses this is" do
      Fabricate(:user, email: "it@clinic.example")
      Fabricate(:secondary_email, user: Fabricate(:user), email: "it@ward.example")

      expect(invitees.email_for(clinic_key)).to be_nil
      expect(invitees.email_for(ward_key)).to be_nil
    end

    it "is still them if they only have a staged account" do
      Fabricate(:staged, email: "it@clinic.example")

      expect(invitees.email_for(clinic_key)).to eq("it@clinic.example")
    end

    it "is nobody if the site has blocked their email domain" do
      SiteSetting.blocked_email_domains = "clinic.example"

      expect(invitees.email_for(clinic_key)).to be_nil
      expect(invitees.email_for(ward_key)).to eq("it@ward.example")
    end

    it "is nobody if the site only allows other email domains" do
      SiteSetting.allowed_email_domains = "ward.example"

      expect(invitees.email_for(clinic_key)).to be_nil
      expect(invitees.email_for(ward_key)).to eq("it@ward.example")
    end

    context "when someone's been invited to have the key" do
      fab!(:invite) { Fabricate(:invite, email: "jo@clinic.example") }

      before { clinic_key.wait_for(invite.email, invited_by: invite.invited_by) }

      it "is nobody, as the key's waiting for them" do
        expect(invitees.email_for(clinic_key)).to be_nil
      end

      it "goes back to the usual address once the invitation has run out" do
        invite.update!(expires_at: 1.day.ago)

        expect(invitees.email_for(clinic_key)).to eq("it@clinic.example")
      end
    end
  end

  describe "#to_a" do
    it "has each person once, with all their keys, whatever capital letters they've used" do
      azure.add_account("clinic-test", email: "IT@Clinic.example")
      sync

      expect(invitees.to_a).to contain_exactly(
        have_attributes(
          email: "it@clinic.example",
          keys: contain_exactly(clinic_key, key("free-clinic-test")),
        ),
        have_attributes(email: "it@ward.example", keys: [ward_key]),
      )
    end

    it "leaves out keys with nobody to invite" do
      clinic_key.update!(user: Fabricate(:user))

      expect(invitees.to_a.map(&:email)).to contain_exactly("it@ward.example")
    end
  end
end
