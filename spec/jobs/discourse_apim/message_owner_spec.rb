# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe Jobs::DiscourseApim::MessageOwner do
  describe "#execute" do
    subject(:execute) { described_class.new.execute(args) }

    fab!(:sam, :admin)
    fab!(:jo) { Fabricate(:user, name: "Jo Bloggs", email: "jo@clinic.example") }
    fab!(:team) { Fabricate(:group, users: [sam]) }
    fab!(:ward) do
      Fabricate(
        :group,
        full_name: "Ward 10",
        messageable_level: Group::ALIAS_LEVELS[:nobody],
        users: [Fabricate(:user)],
      )
    end

    let(:azure) { FakeAzure.new }
    let(:clinic_key) { key("free-clinic") }
    let(:notice) do
      clinic_key.notices.suspended.create!(
        reason: "Your contract has ended.\n\nTalk to us about a new one.",
        user: sam,
      )
    end
    # Discourse gives a job its arguments with string keys
    let(:args) do
      { about: "suspended", key_id: clinic_key.id, notice_id: notice.id }.with_indifferent_access
    end
    let(:private_message) { Topic.private_messages.sole }

    before do
      set_up_apim
      SiteSetting.discourse_apim_team_group = team.id
      azure.add_account("clinic", email: jo.email)
      sync
      ActionMailer::Base.deliveries.clear
    end

    it "tells somebody what's happened and why, with your team there to answer questions" do
      execute

      expect(private_message).to have_attributes(
        user: Discourse.system_user,
        title: "Your API key has been suspended",
        allowed_users: contain_exactly(Discourse.system_user, jo),
        allowed_groups: [team],
      )
      expect(private_message.first_post.raw).to eq(<<~TEXT.strip)
        Hello Jo Bloggs,

        We've suspended your API key (Free), so any calls made with it are being rejected. This is why:

        > Your contract has ended.
        >
        > Talk to us about a new one.

        The key itself hasn't changed. If we turn it back on, everything that uses it will work again.

        [See your keys](#{Discourse.base_url}/u/#{jo.username}/apim)

        If you have any questions, reply to this message.
      TEXT
    end

    context "when there's no team to reply to" do
      before { SiteSetting.discourse_apim_team_group = "" }

      it "doesn't ask them to" do
        execute

        expect(private_message.allowed_groups).to be_empty
        expect(private_message.first_post.raw).to end_with("If you have any questions, contact us.")
      end
    end

    context "when a group has the key" do
      before { clinic_key.update!(user: nil, group: ward) }

      it "tells the group, even if nobody can usually message it" do
        execute

        expect(private_message).to have_attributes(
          allowed_users: [Discourse.system_user],
          allowed_groups: contain_exactly(ward, team),
          first_post: have_attributes(raw: start_with("Hello Ward 10,")),
        )
      end
    end

    context "when your team has the key" do
      before { clinic_key.update!(user: nil, group: team) }

      it "only tells them once" do
        execute

        expect(private_message.allowed_groups).to eq([team])
      end
    end

    context "when it's asking them to replace the key" do
      let(:notice) do
        clinic_key.notices.replacement_due.create!(
          reason: "It's an old one.",
          due_on: Date.new(2027, 1, 22),
          user: sam,
        )
      end

      before do
        freeze_time Time.utc(2026, 12, 25, 9)
        args[:about] = "replacement_due"
      end

      it "says when by" do
        execute

        expect(private_message.title).to eq("Please replace your API key by 22 January 2027")
        expect(private_message.first_post.raw).to include(
          "Please replace your API key (Free) by 22 January 2027. This is why:",
          "> It's an old one.",
        )
      end
    end

    context "when there's nothing to explain" do
      before { args.merge!(about: "reactivated", notice_id: nil) }

      it "only says what's happened" do
        execute

        expect(private_message.title).to eq("Your API key is working again")
        expect(private_message.first_post.raw).to include(
          "calls made with it work again.\n\nIt's the same key",
        )
      end
    end

    context "when nobody has the key any more" do
      before { clinic_key.update!(user: nil) }

      it "tells nobody" do
        execute

        expect(Topic.private_messages).to be_empty
      end
    end

    context "when the key has been deleted" do
      before do
        notice
        clinic_key.destroy!
      end

      it "tells nobody" do
        execute

        expect(Topic.private_messages).to be_empty
      end
    end

    context "with a shared mailbox" do
      let(:email) { ActionMailer::Base.deliveries.sole }
      let(:mailbox) do
        DiscourseApim::Recipient.create!(
          email: "integrations@ward.example",
          owner_group: ward,
          frequency: "monthly",
          confirmed_at: Time.now,
        )
      end

      before do
        notice.update!(reason: "It was in a <script> on your website.")
        clinic_key.update!(user: nil, group: ward)
        args[:mailbox_id] = mailbox.id
      end

      it "only emails that, as the group has a message" do
        execute

        expect(Topic.private_messages).to be_empty
        expect(email).to have_attributes(
          to: ["integrations@ward.example"],
          subject: include("Your API key has been suspended (Ward 10)"),
        )
        expect(email.text_part.body.to_s).to include(
          "We've suspended your API key (Free)",
          "It was in a <script> on your website.",
          # There's nobody to reply to
          "If you have any questions, contact us.",
        )
        expect(email.html_part.body.to_s).to include("It was in a &lt;script&gt; on your website.")
      end

      it "doesn't if it isn't theirs any more" do
        mailbox.update!(confirmed_at: nil)
        execute

        expect(ActionMailer::Base.deliveries).to be_empty
      end
    end
  end
end
