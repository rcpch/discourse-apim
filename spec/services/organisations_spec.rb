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
    make("d", "sam@team.example", name: "Southmere Practice", contact: "it@southmere.example")

    expect(grouped).to eq(
      [
        ["Northshire Hospital", "a"],
        ["Eastvale Clinic", "b"],
        ["Westford Surgery", "c"],
        %w[southmere.example d],
      ],
    )
  end
end
