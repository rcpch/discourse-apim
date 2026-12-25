# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe Jobs::DiscourseApim::MessageCustomer do
  describe "#execute" do
    subject(:execute) { described_class.new.execute(args) }

    fab!(:sender, :admin)
    fab!(:jo) { Fabricate(:user, email: "jo@clinic.example") }
    fab!(:kim, :user)
    fab!(:ward) do
      Fabricate(:group, messageable_level: Group::ALIAS_LEVELS[:everyone], users: [kim])
    end

    let(:azure) { FakeAzure.new }
    let(:clinic_keys) { [key("free-clinic"), key("paid-clinic")] }
    let(:ward_key) { key("free-ward") }
    let(:key_ids) { clinic_keys.map(&:id) }
    # Discourse gives a job its arguments with string keys
    let(:args) do
      {
        user_id: sender.id,
        key_ids:,
        title: "Planned maintenance",
        message: "Our API will be off on Sunday morning.",
      }.with_indifferent_access
    end
    let(:private_message) { Topic.private_messages.sole }

    before do
      set_up_apim
      %w[free paid].each { |product| azure.add_account("clinic", email: jo.email, product:) }
      azure.add_account("ward", email: "it@ward.example")
      sync
      ward_key.update!(group: ward)
    end

    it "sends a person one message, which only they and the sender can see" do
      execute

      expect(private_message).to have_attributes(
        user: sender,
        title: "Planned maintenance",
        first_post: have_attributes(raw: "Our API will be off on Sunday morning."),
        allowed_users: contain_exactly(sender, jo),
        allowed_groups: [],
      )
    end

    it "leaves a note of it with every key it's about" do
      execute

      expect(DiscourseApim::Note.pluck(:key_id)).to match_array(key_ids)
      expect(DiscourseApim::Note.all).to all(
        have_attributes(user: sender, topic: private_message, text: "Planned maintenance"),
      )
    end

    context "when a group has the key" do
      let(:key_ids) { [ward_key.id] }

      it "sends the message to the group" do
        execute

        expect(private_message).to have_attributes(
          user: sender,
          allowed_users: [sender],
          allowed_groups: [ward],
        )
      end
    end

    context "when the sender's account has been deleted" do
      before { sender.destroy! }

      it "sends nothing" do
        execute

        expect(Topic.private_messages).to be_empty
      end
    end

    context "when the sender isn't allowed to message customers any more" do
      before { sender.revoke_admin! }

      it "sends nothing" do
        execute

        expect(Topic.private_messages).to be_empty
      end
    end

    context "when the note can't be saved" do
      before { DB.exec("ALTER TABLE discourse_apim_notes ADD CHECK (topic_id IS NULL)") }

      it "sends nothing, so that trying again won't send them two" do
        expect { execute }.to raise_error(ActiveRecord::StatementInvalid)
        expect(Topic.private_messages).to be_empty
      end
    end
  end
end
