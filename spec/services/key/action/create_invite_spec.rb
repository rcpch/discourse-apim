# frozen_string_literal: true

require_relative "../../../support/fake_azure"

RSpec.describe DiscourseApim::Key::Action::CreateInvite do
  describe ".call" do
    subject(:invite) do
      described_class.call(email: "jo@clinic.example", message:, guardian: acting_user.guardian)
    end

    fab!(:acting_user, :user)

    let(:message) { "This is for your key" }

    context "when they haven't invited this person before" do
      it "makes an invitation, with the message and who it's from" do
        expect(invite.reload).to have_attributes(
          email: "jo@clinic.example",
          custom_message: "This is for your key",
          invited_by: acting_user,
        )
      end

      it "leaves it for Discourse to email, so that it's only sent once" do
        expect { invite }.not_to change { Jobs::InviteEmail.jobs.size }
        expect_enqueued_with(job: :invite_email, args: { invite_id: invite.id }) do
          Jobs::ProcessBulkInviteEmails.new.execute({})
        end
      end
    end

    context "when they've already sent this person an invitation" do
      fab!(:earlier_invite) do
        Fabricate(
          :invite,
          email: "jo@clinic.example",
          invited_by: acting_user,
          custom_message: "An earlier message",
          emailed_status: Invite.emailed_status_types[:sent],
        )
      end

      it "sends the same one again, with the new message" do
        expect(invite).to eq(earlier_invite)
        expect(earlier_invite.reload.custom_message).to eq("This is for your key")
        expect_enqueued_with(job: :invite_email, args: { invite_id: earlier_invite.id }) do
          Jobs::ProcessBulkInviteEmails.new.execute({})
        end
      end
    end

    context "when they've only made this person a link" do
      fab!(:earlier_invite) do
        Fabricate(
          :invite,
          email: "jo@clinic.example",
          invited_by: acting_user,
          emailed_status: Invite.emailed_status_types[:not_required],
        )
      end

      it "emails it to them too" do
        expect(invite).to eq(earlier_invite)
        expect_enqueued_with(job: :invite_email, args: { invite_id: earlier_invite.id }) do
          Jobs::ProcessBulkInviteEmails.new.execute({})
        end
      end
    end

    context "when they've pasted a key into the message" do
      let(:azure) { FakeAzure.new }
      let(:message) { "Your key is #{azure.secret("free-clinic")}" }

      before do
        set_up_apim
        azure.add_account("clinic", email: "it@clinic.example")
        sync
        DiscourseApim::Fingerprints.new.update
      end

      it "leaves the key out" do
        expect(invite.reload.custom_message).to eq("Your key is [API key removed]")
      end
    end

    context "when Discourse won't accept the address" do
      before { ScreenedEmail.block("jo@clinic.example") }

      it "gives back an invitation that hasn't been saved, and says why" do
        expect(invite).to be_new_record
        expect(invite.errors[:email]).to contain_exactly(I18n.t("user.email.blocked"))
      end
    end

    context "when they've sent too many invitations" do
      before do
        RateLimiter.enable
        SiteSetting.max_invites_per_day = 1
        Fabricate(:invite, email: "kim@clinic.example", invited_by: acting_user)
      end

      it "passes on Discourse's error" do
        expect { invite }.to raise_error(RateLimiter::LimitExceeded)
      end
    end
  end
end
