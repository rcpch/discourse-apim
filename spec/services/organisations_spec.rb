# frozen_string_literal: true

RSpec.describe DiscourseApim::Organisations do
  fab!(:admin) { Fabricate(:admin, email: "sam@team.example") }

  before { SiteSetting.discourse_apim_shared_email_domains = "mail.example" }

  def make(id, email, name: "Free #{email}", **details)
    DiscourseApim::Key.create!(
      azure_id: id,
      azure_user_email: email,
      display_name: name,
      state: "active",
      **details,
    )
  end

  def grouped
    keys = DiscourseApim::Key.order(:id).to_a
    described_class.new.group(keys).map { |name, together| [name, *together.map(&:azure_id)] }
  end

  it "goes by where people work, or who they are if their address doesn't say" do
    make("a", "jane@clinic.example")
    make("b", "Kim@Clinic.example")
    make("c", "chris@mail.example")
    make("d", "Chris@mail.example", name: "Chris's app")
    # These could be two different people
    make("e", "alex@mail.example", user: Fabricate(:user, name: "Alex Jones"))
    make("f", "alex2@mail.example", user: Fabricate(:user, name: "Alex Jones"))

    expect(grouped).to eq(
      [
        %w[clinic.example a b],
        %w[chris@mail.example c d],
        ["Alex Jones", "e"],
        ["Alex Jones", "f"],
      ],
    )
  end

  it "uses the name somebody's typed in, for everyone at the same place" do
    make("a", "jane@clinic.example")
    make("b", "kim@clinic.example", organisation: "Northshire Clinic")
    make("c", "dev@supplier.example", organisation: "northshire  clinic")
    expect(grouped).to eq([["Northshire Clinic", "a", "b", "c"]])

    # Now there's no telling which of them the other key is for
    make("d", "sue@clinic.example", organisation: "Eastvale Clinic")
    expect(grouped).to eq(
      [%w[clinic.example a], ["Northshire Clinic", "b", "c"], ["Eastvale Clinic", "d"]],
    )
  end

  it "goes by the group a key belongs to" do
    hospital = Fabricate(:group, name: "hospital", full_name: "Northshire Hospital")
    make("a", "jane@clinic.example", group: hospital)
    make("b", "kim@clinic.example")

    expect(grouped).to eq([["Northshire Hospital", "a"], %w[clinic.example b]])
  end

  it "keeps the customers your team made keys for apart" do
    SiteSetting.contact_email = "help@office.example"
    make("a", "sam@team.example", name: "Northshire Hospital")
    make("b", "alex@team.example", name: "Eastvale Clinic")
    make("c", "customers@office.example", name: "Westford Surgery")
    # Somebody has to look after each of them until then, or be who to write to about it
    make("d", "sam@team.example", name: "Southmere Practice", user: admin)
    make("e", "sam@team.example", name: "Harbour Health", user: admin)
    make("f", "sam@team.example", name: "Lakeside Trust", contact: "alex@team.example")

    expect(grouped).to eq(
      [
        ["Northshire Hospital", "a"],
        ["Eastvale Clinic", "b"],
        ["Westford Surgery", "c"],
        ["Southmere Practice", "d"],
        ["Harbour Health", "e"],
        ["Lakeside Trust", "f"],
      ],
    )
  end

  it "still calls them that once somebody there has their key" do
    jane = Fabricate(:user, name: "Jane Smith", email: "jane@northshire.example")
    kim = Fabricate(:user, name: "Kim Lee", email: "kim@mail.example")
    hospital = make("a", "sam@team.example", name: "Northshire Hospital")
    clinic = make("b", "sam@team.example", name: "Eastvale Clinic")
    named = [["Northshire Hospital", "a"], ["Eastvale Clinic", "b"]]

    hospital.update!(contact: jane.email)
    clinic.wait_for(kim.email, invited_by: admin)
    expect(grouped).to eq(named)

    hospital.update!(contact: nil, user: jane)
    clinic.update!(user: kim)
    expect(grouped).to eq(named)

    clinic.update!(group: Fabricate(:group, full_name: "Eastvale Digital"))
    expect(grouped).to eq([["Northshire Hospital", "a"], ["Eastvale Digital", "b"]])
  end

  it "goes by where they work once they have another key" do
    jane = Fabricate(:user, name: "Jane Smith", email: "jane@northshire.example")
    make("a", "sam@team.example", name: "Hospital, live", user: jane)
    make("b", "sam@team.example", name: "Hospital, test", contact: "it@northshire.example")
    make("c", "kim@northshire.example")
    alex = Fabricate(:user, name: "Alex Jones", email: "alex@mail.example")
    make("d", "sam@team.example", name: "App, live", user: alex)
    make("e", "sam@team.example", name: "App, test", user: alex)

    expect(grouped).to eq([%w[northshire.example a b c], ["Alex Jones", "d", "e"]])
  end
end
