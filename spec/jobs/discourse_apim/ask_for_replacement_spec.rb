# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe Jobs::DiscourseApim::AskForReplacement do
  describe "#execute" do
    subject(:execute) { described_class.new.execute(args) }

    fab!(:sam, :admin)
    fab!(:jo) { Fabricate(:user, name: "Jo Bloggs", email: "jo@clinic.example") }

    let(:azure) { FakeAzure.new }
    let(:clinic_keys) { [key("free-clinic"), key("paid-clinic")] }
    let(:new_spare) { false }
    let(:notices) do
      clinic_keys.map do |key|
        key.notices.replacement_due.create!(
          reason: "Old keys aren't safe.",
          due_on: Date.new(2027, 1, 22),
          new_spare:,
          user: sam,
        )
      end
    end
    let(:args) { { notice_ids: notices.map(&:id) }.with_indifferent_access }
    let(:private_message) { Topic.private_messages.sole }

    before do
      freeze_time Time.utc(2026, 12, 28, 14, 30)
      set_up_apim
      %w[free paid].each { |product| azure.add_account("clinic", email: jo.email, product:) }
      sync
      args
    end

    it "asks about all of their keys at once" do
      execute

      expect(private_message).to have_attributes(
        title: "Please replace your API keys by 22 January 2027",
        allowed_users: contain_exactly(Discourse.system_user, jo),
      )
      expect(private_message.first_post.raw).to eq(<<~TEXT.strip)
        Hello Jo Bloggs,

        Please replace your 2 API keys (Free and Paid) by 22 January 2027. This is why:

        > Old keys aren't safe.

        Nothing has to stop working. Choose 'Replace key' beside each one on your API keys page to get a new one. The old and new keys both work until you turn the old one off, so you can update your systems first.

        [See your keys](#{Discourse.base_url}/u/#{jo.username}/apim)

        If you have any questions, contact us.
      TEXT
    end

    context "when their spares are being replaced too" do
      let(:new_spare) { true }

      it "asks them to check which ones they use" do
        execute
        expect(private_message.first_post.raw).to include(
          "Before you start, check that your systems use the keys on that page.",
        )
      end
    end

    it "leaves out any they've replaced since" do
      notices.first.update!(resolved_at: Time.now)
      execute

      expect(private_message.title).to eq("Please replace your API key by 22 January 2027")
      expect(private_message.first_post.raw).to include("your API key (Paid)")
    end

    it "leaves out any that somebody else has now" do
      clinic_keys.last.update!(user: Fabricate(:user))
      execute

      expect(private_message.first_post.raw).to include("your API key (Free)")
    end

    it "asks nobody if there's nothing left to replace" do
      DiscourseApim::OwnerNotice.resolve
      execute

      expect(Topic.private_messages).to be_empty
    end

    it "only emails a shared mailbox, as the group has a message" do
      ward = Fabricate(:group, users: [jo])
      clinic_keys.each { |key| key.update!(user: nil, group: ward) }
      mailbox =
        DiscourseApim::Recipient.create!(
          email: "integrations@ward.example",
          owner_group: ward,
          frequency: "monthly",
          confirmed_at: Time.now,
        )
      ActionMailer::Base.deliveries.clear
      described_class.new.execute(args.merge(mailbox_id: mailbox.id))

      expect(Topic.private_messages).to be_empty
      expect(ActionMailer::Base.deliveries.sole).to have_attributes(
        to: ["integrations@ward.example"],
        subject: include("Please replace your API keys by 22 January 2027"),
      )
    end
  end
end
