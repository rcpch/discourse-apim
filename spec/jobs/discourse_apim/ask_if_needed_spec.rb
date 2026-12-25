# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe Jobs::DiscourseApim::AskIfNeeded do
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
    let(:clinic_keys) { [key("free-clinic"), key("paid-clinic")] }
    let(:token) { SecureRandom.hex(32) }
    let(:email) { nil }
    let(:idle_checks) do
      clinic_keys.map do |key|
        ask_if_needed(key, by: sam, email:, due_on: Date.new(2027, 1, 22), token:)
      end
    end
    let(:message) { nil }
    # Discourse gives a job its arguments with string keys
    let(:args) { { token:, message: }.with_indifferent_access }
    let(:private_message) { Topic.private_messages.sole }
    let(:sent) { ActionMailer::Base.deliveries.sole }

    before do
      freeze_time Time.utc(2026, 12, 25, 14, 30)
      set_up_apim
      SiteSetting.discourse_apim_team_group = team.id
      %w[free paid].each do |product|
        azure.add_account("clinic", email: jo.email, product:, created: "2026-03-01T09:00:00Z")
      end
      sync
      clinic_keys.last.update!(last_called_at: Time.utc(2026, 7, 14, 10))
      idle_checks
      ActionMailer::Base.deliveries.clear
    end

    it "asks somebody about all of their keys at once, with your team there to answer questions" do
      execute

      expect(private_message).to have_attributes(
        user: Discourse.system_user,
        title: "Do you still need your API keys?",
        allowed_users: contain_exactly(Discourse.system_user, jo),
        allowed_groups: [team],
      )
      expect(private_message.first_post.raw).to eq(<<~TEXT.strip)
        Hello Jo Bloggs,

        Nobody seems to be using your API key (Free, for Growth API). There haven't been any calls since it was made, on 1 March.

        Nobody seems to be using your API key (Paid, for Growth API). The last call was on 14 July.

        Please tell us by 22 January 2027 whether you still need them. If we don't hear from you, we might turn them off, so that nobody else can use them without you noticing. You'd still be able to turn them back on.

        [Answer](#{Discourse.base_url}/u/#{jo.username}/apim)

        If you have any questions, reply to this message.
      TEXT
    end

    it "leaves out any that have been used since" do
      clinic_keys.first.update!(last_called_at: 1.minute.ago)
      execute

      expect(private_message.title).to eq("Do you still need your API key?")
      expect(private_message.first_post.raw).to include("(Paid, for Growth API)")
      expect(private_message.first_post.raw).not_to include("(Free, for Growth API)")
    end

    it "asks nobody if they've already answered about all of them" do
      idle_checks.each { |idle_check| idle_check.resolve("kept") }
      execute

      expect(Topic.private_messages).to be_empty
    end

    it "asks nobody if whoever had them has gone" do
      clinic_keys.each { |key| key.update!(user: nil) }
      execute

      expect(Topic.private_messages).to be_empty
      expect(ActionMailer::Base.deliveries).to be_empty
    end

    context "when your team has something to add" do
      let(:message) { "We're having a tidy-up.\n\nOld keys are easy to lose." }

      it "quotes it" do
        execute

        expect(private_message.first_post.raw).to include(
          "The last call was on 14 July.\n\n> We're having a tidy-up.\n>\n> Old keys are easy to lose.\n\nPlease tell us",
        )
      end
    end

    context "when a group has them" do
      before { clinic_keys.each { |key| key.update!(user: nil, group: ward) } }

      it "asks the group, even if nobody can usually message it" do
        execute

        expect(private_message).to have_attributes(
          allowed_users: [Discourse.system_user],
          allowed_groups: contain_exactly(ward, team),
          first_post: have_attributes(raw: start_with("Hello Ward 10,")),
        )
      end

      context "with a shared mailbox" do
        let(:mailbox) do
          DiscourseApim::Recipient.create!(
            email: "integrations@ward.example",
            owner_group: ward,
            frequency: "monthly",
            confirmed_at: Time.now,
          )
        end

        before { args[:mailbox_id] = mailbox.id }

        it "only emails that, as the group has a message" do
          execute

          expect(Topic.private_messages).to be_empty
          expect(sent).to have_attributes(
            to: ["integrations@ward.example"],
            subject: include("Do you still need your API keys? (Ward 10)"),
          )
          expect(sent.text_part.body.to_s).to include(
            "whether you still need them",
            "#{Discourse.base_url}/g/#{ward.name}/apim",
          )
        end

        it "doesn't if it isn't theirs any more" do
          mailbox.update!(confirmed_at: nil)
          execute

          expect(ActionMailer::Base.deliveries).to be_empty
        end
      end
    end

    context "when nobody has them here" do
      let(:email) { "it@clinic.example" }

      before do
        SiteSetting.title = "Health APIs"
        SiteSetting.contact_email = "apis@team.example"
        clinic_keys.each { |key| key.update!(user: nil) }
      end

      it "emails them a link, so that they don't have to join to answer" do
        execute

        expect(Topic.private_messages).to be_empty
        expect(sent).to have_attributes(
          to: ["it@clinic.example"],
          reply_to: ["apis@team.example"],
          subject: include("Do you still need your API keys?"),
        )
        expect(sent.text_part.body.to_s).to include(
          "(Free, for Growth API)",
          "whether you still need them",
          "If you have any questions, reply to this email.",
          "You're getting this because you have an API key from Health APIs.",
          "#{Discourse.base_url}/apim/unused-keys/#{token}",
        )
        expect(sent.html_part.body.to_s).to include(
          %(href="#{Discourse.base_url}/apim/unused-keys/#{token}"),
        )
      end

      it "doesn't say to reply if nobody reads that address" do
        SiteSetting.contact_email = ""
        execute

        expect(sent.text_part.body.to_s).not_to include("reply")
      end
    end
  end
end
