# frozen_string_literal: true

require_relative "../../../support/fake_azure"

RSpec.describe DiscourseApim::Key::Action::FindOrCreate do
  describe ".call" do
    subject(:found_key) { described_class.call(owner:, plan:, details:) }

    fab!(:jo) { Fabricate(:user, email: "jo@clinic.example") }
    fab!(:kim, :user)
    fab!(:group) { Fabricate(:group, name: "Northshire", users: [jo]) }

    let(:azure) { FakeAzure.new }
    let(:plan) { DiscourseApim::Plan.find_by(azure_id: "free") }
    let(:owner) { jo }
    let(:details) { { organisation: "Northshire Clinic" } }

    before do
      set_up_apim
      sync
    end

    context "when they already have one on the plan" do
      let(:clinic_key) { key("free-clinic") }

      before do
        azure.add_account("clinic", email: "it@clinic.example")
        sync
        clinic_key.update!(user: jo, assigned: true, purpose: "Charts")
      end

      it "gives them that, whichever Azure user it belongs to" do
        expect { found_key }.not_to change { azure.subscriptions.keys }
        expect(found_key).to eq(clinic_key)
      end

      it "updates what they've said about it, and leaves the rest" do
        found_key

        expect(clinic_key.reload).to have_attributes(
          organisation: "Northshire Clinic",
          purpose: "Charts",
        )
      end

      context "when it's been turned off" do
        before { clinic_key.update!(state: "suspended") }

        it "refuses, and doesn't make another" do
          expect { found_key }.to raise_error(described_class::Suspended)
          expect(azure.subscriptions.keys).to contain_exactly("free-clinic")
        end
      end
    end

    context "when they have one in Azure that we don't know about yet" do
      before { azure.add_account("clinic", email: jo.email) }

      it "gives them that" do
        expect { found_key }.not_to change { azure.subscriptions.keys }
        expect(found_key).to have_attributes(azure_id: "free-clinic", user: jo)
      end

      context "when it's been turned off" do
        before { azure.change_subscription_state(sid: "free-clinic", state: "suspended") }

        it "refuses, and leaves it turned off" do
          expect { found_key }.to raise_error(described_class::Suspended)
          expect(azure.subscriptions["free-clinic"]["properties"]["state"]).to eq("suspended")
          expect(DiscourseApim::Key.count).to eq(0)
        end
      end
    end

    context "when they don't have one" do
      it "makes one in their name" do
        expect(found_key.reload).to have_attributes(
          azure_id: /\Afree-discourse-user-#{jo.id}-\h{8}\z/,
          user: jo,
          group: nil,
          plan:,
          state: "active",
          organisation: "Northshire Clinic",
        )
      end

      it "makes them an Azure user, with their own address" do
        found_key

        expect(azure.users.values.sole["properties"]).to eq(
          "email" => "jo@clinic.example",
          "firstName" => "jo",
          "lastName" => "clinic.example",
        )
      end
    end

    context "when they already have an Azure user" do
      before { azure.add_account("clinic", email: jo.email, product: "paid") }

      it "uses that one" do
        expect { found_key }.not_to change { azure.users }
        expect(found_key.azure_id).to eq("free-clinic")
      end
    end

    context "when it's for a group" do
      let(:owner) { group }

      it "makes one for all of them" do
        expect(found_key.reload).to have_attributes(user: nil, group:, plan:)
      end

      it "makes up an address, as Azure needs one" do
        found_key
        azure_user = azure.users.values.sole

        expect(azure_user["properties"]).to eq(
          "email" =>
            "#{azure_user["name"]}@discourse-group-placeholders.#{Discourse.current_hostname}",
          "firstName" => "Northshire",
          "lastName" => "discourse group",
        )
        expect(found_key.azure_contact).to be_nil
      end
    end

    context "when a group they're in has one on the plan" do
      let!(:group_key) { described_class.call(owner: group, plan:) }

      it "makes them their own, and leaves the group's alone" do
        expect(found_key).not_to eq(group_key)
        expect(found_key).to have_attributes(user: jo, group: nil)
        expect(group_key.reload).to have_attributes(user: nil, group:, organisation: nil)
      end
    end

    context "when the ID it would have is taken by one that's been moved off the plan" do
      before do
        azure.add_account("clinic", email: jo.email, scope: "/apis/growth")
        sync
      end

      it "makes one with a different ID, and leaves the other where it is" do
        expect(found_key.azure_id).to match(/\Afree-clinic-\h{8}\z/)
        expect(azure.subscriptions["free-clinic"]["properties"]["scope"]).to eq("/apis/growth")
      end
    end

    context "when your team has given the one in their name to somebody else" do
      before do
        azure.add_account("clinic", email: jo.email)
        sync
        key("free-clinic").update!(user: kim, assigned: true)
      end

      it "leaves it with them, and makes another" do
        expect(found_key).to have_attributes(azure_id: /\Afree-clinic-\h{8}\z/, user: jo)
        expect(key("free-clinic")).to have_attributes(user: kim, organisation: nil)
      end
    end

    context "when your team is keeping the one in their name for somebody they've invited" do
      fab!(:invite) { Fabricate(:invite, email: "sam@clinic.example") }

      before do
        azure.add_account("clinic", email: "it@clinic.example")
        sync
        key("free-clinic").wait_for(invite.email, invited_by: invite.invited_by)
        jo.update!(email: "it@clinic.example")
      end

      it "keeps it for them, and makes another" do
        expect(found_key.azure_id).to match(/\Afree-clinic-\h{8}\z/)
        expect(key("free-clinic")).to have_attributes(owner: nil, invited_email: invite.email)
      end
    end

    context "when Azure won't say which ones they have" do
      before do
        azure.stubs(:list_subscriptions_for_user).raises(
          DiscourseApim::AzureApim::Error.new("Not now"),
        )
      end

      it "passes on Azure's error, instead of making one they might not need" do
        expect { found_key }.to raise_error(DiscourseApim::AzureApim::Error, "Not now")
        expect(azure.subscriptions).to be_empty
      end
    end
  end
end
