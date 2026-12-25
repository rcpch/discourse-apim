# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe ReviewableApimPlanRequest do
  fab!(:admin)
  fab!(:moderator)
  fab!(:ann, :user)

  let(:azure) { FakeAzure.new }
  let(:clinic_key) { key("free-clinic") }
  let(:paid_plan) { DiscourseApim::Plan.find_by(azure_id: "paid") }
  let(:plan_request) { ask_for_plan(clinic_key, by: ann) }
  let(:moderators) { Group::AUTO_GROUPS[:moderators].to_s }

  before do
    set_up_apim
    azure.add_account("clinic", email: ann.email)
    sync
    clinic_key.update!(user: ann)
  end

  def let_moderators_answer
    SiteSetting.discourse_apim_dashboard_groups = moderators
    SiteSetting.discourse_apim_manager_groups = moderators
  end

  describe ".for_moderators?" do
    it "is true if they can see and change the dashboard" do
      let_moderators_answer

      expect(described_class).to be_for_moderators
    end

    it "is false if they can only see it" do
      SiteSetting.discourse_apim_dashboard_groups = moderators

      expect(described_class).not_to be_for_moderators
    end
  end

  describe ".close_for_deleted_keys" do
    it "closes the ones whose key has gone, and says why" do
      azure.add_account("ward", email: "ward@example.org")
      sync
      key("free-ward").update!(user: admin)
      ward_request = ask_for_plan(key("free-ward"), by: admin)
      plan_request
      clinic_key.destroy!
      described_class.close_for_deleted_keys

      expect(ward_request.reload).to be_pending
      expect(plan_request.reload).to be_ignored
      expect(plan_request.reviewable_notes.sole.content).to eq(
        "This key has been deleted in Azure.",
      )
    end
  end

  describe "#visible_to?" do
    it "is only for admins if moderators can't answer" do
      expect(plan_request.visible_to?(admin.guardian)).to eq(true)
      expect(plan_request.visible_to?(moderator.guardian)).to eq(false)
    end

    it "is for moderators too if they can" do
      let_moderators_answer

      expect(plan_request.visible_to?(moderator.guardian)).to eq(true)
      expect(plan_request.visible_to?(ann.guardian)).to eq(false)
    end
  end

  describe "#actions_for" do
    def actions(user, **args)
      plan_request.actions_for(user.guardian, args).to_a.map(&:server_action)
    end

    it "lets anyone who can change the dashboard answer" do
      expect(actions(admin)).to contain_exactly("approve_apim_plan", "decline_apim_plan")
      expect(actions(moderator)).to be_empty
    end

    it "only lets customers withdraw it" do
      expect(actions(ann)).to be_empty
      expect(actions(ann, by_customer: true)).to contain_exactly("withdraw")
    end

    it "is empty once it's been answered" do
      plan_request.perform(admin, :approve_apim_plan)

      expect(actions(admin)).to be_empty
      expect(actions(ann, by_customer: true)).to be_empty
    end
  end

  describe "#perform" do
    before { Jobs.run_immediately! }

    let(:message) { Topic.private_messages.sole }

    context "when approving" do
      let(:result) { plan_request.perform(admin, :approve_apim_plan) }

      def expect_problem(problem)
        expect(result).not_to be_success
        expect(result.errors.full_messages).to contain_exactly(problem)
        expect(plan_request.reload).to be_pending
        expect(Topic.private_messages).to be_empty
      end

      it "moves the key" do
        expect(result).to be_success
        expect(plan_request.reload).to be_approved
        expect(clinic_key.reload.plan).to eq(paid_plan)
      end

      it "tells whoever asked" do
        result

        expect(message).to have_attributes(
          title: "Your API key has moved to Paid",
          user: Discourse.system_user,
          allowed_users: contain_exactly(Discourse.system_user, ann),
          allowed_groups: be_empty,
        )
        expect(message.first_post.raw).to include(
          "We've moved your API key from Free to Paid, as you asked.",
          "#{Discourse.base_url}/u/#{ann.username}/apim",
          "If you have any questions, contact us.",
        )
      end

      it "links to their group's page if a group has the key" do
        clinic = Fabricate(:group)
        clinic.add_owner(ann)
        clinic_key.update!(group: clinic)
        result

        expect(message.first_post.raw).to include("#{Discourse.base_url}/g/#{clinic.name}/apim")
      end

      it "still tells them if somebody has already moved the key in Azure" do
        plan_request
        azure.move_subscription(sid: "free-clinic", product: "paid")
        sync

        expect(result).to be_success
        expect(message.first_post.raw).to include("from Free to Paid")
      end

      it "doesn't if the key has been turned off" do
        plan_request
        clinic_key.update!(state: "suspended")

        expect_problem("This key has been turned off, so it can't be moved.")
      end

      it "doesn't if the key has been deleted" do
        plan_request
        clinic_key.destroy!

        expect_problem("This key has been deleted in Azure.")
      end

      it "doesn't if the plan has been deleted" do
        plan_request
        paid_plan.destroy!

        expect_problem("This plan has been deleted in Azure.")
      end

      it "doesn't if the plan has lost an API that the key can use" do
        plan_request
        paid_plan.update!(api_ids: [])

        expect_problem(<<~TEXT.squish)
          Paid doesn't have every API that this key can use now, so moving it would stop some of
          their calls from working.
        TEXT
      end

      it "doesn't if Azure won't move it" do
        azure.stubs(:move_subscription).raises(DiscourseApim::AzureApim::Error.new("Not now"))

        expect_problem("Azure didn't move the key: Not now")
        expect(clinic_key.reload.name).to eq("Free")
      end
    end

    context "when turning it down" do
      let(:result) { plan_request.perform(admin, :decline_apim_plan, { reason: }) }
      let(:reason) { " Your contract runs until March. " }

      it "leaves the key as it is, and keeps the reason" do
        expect(result).to be_success
        expect(plan_request.reload).to be_rejected
        expect(plan_request.reviewable_notes.sole).to have_attributes(
          user: admin,
          content: "Your contract runs until March.",
        )
        expect(clinic_key.reload.name).to eq("Free")
      end

      it "tells whoever asked why" do
        result

        expect(message.title).to eq("Your request to move your API key to Paid")
        expect(message.first_post.raw).to include("Your contract runs until March.")
      end

      context "without saying why" do
        let(:reason) { " " }

        it "doesn't" do
          expect(result).not_to be_success
          expect(result.errors.full_messages).to contain_exactly(
            "Say why, so that we can tell them.",
          )
          expect(plan_request.reload).to be_pending
          expect(Topic.private_messages).to be_empty
        end
      end
    end

    context "when there's a team" do
      fab!(:team, :group)

      before { SiteSetting.discourse_apim_team_group = team.id }

      it "lets the customer reply to them" do
        plan_request.perform(admin, :approve_apim_plan)

        expect(message.allowed_groups).to contain_exactly(team)
        expect(message.first_post.raw).to include(
          "If you have any questions, reply to this message.",
        )
      end
    end
  end
end
