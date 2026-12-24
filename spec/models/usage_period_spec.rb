# frozen_string_literal: true

RSpec.describe DiscourseApim::UsagePeriod do
  before do
    freeze_time Time.utc(2026, 12, 24, 14, 30)
    figures_from Time.utc(2025, 3, 12, 9)
    SiteSetting.discourse_apim_year_start_month = 4
  end

  def figures_from(time)
    PluginStore.set("discourse-apim", "known_from", time.iso8601)
  end

  describe ".years" do
    it "has every year there are figures for, with the latest first" do
      expect(described_class.years.map { |year| [year.id, year.name] }).to eq(
        [["2026", "2026/27 so far"], %w[2025 2025/26], %w[2024 2024/25]],
      )

      SiteSetting.discourse_apim_year_start_month = 1
      expect(described_class.years.map { |year| [year.id, year.name] }).to eq(
        [["2026", "2026 so far"], %w[2025 2025]],
      )
    end

    it "has the current year if there aren't any figures yet" do
      PluginStore.remove("discourse-apim", "known_from")

      expect(described_class.years.sole).to have_attributes(id: "2026", known_months: [])
    end
  end

  describe ".find" do
    it "finds a year or a month" do
      expect(described_class.find("2025")).to have_attributes(
        starts_on: Date.new(2025, 4, 1),
        ends_on: Date.new(2026, 3, 31),
        so_far?: false,
      )
      expect(described_class.find("2026-02")).to have_attributes(
        starts_on: Date.new(2026, 2, 1),
        ends_on: Date.new(2026, 2, 28),
        name: "February 2026",
      )
    end

    it "only finds ones there are figures for" do
      expect(described_class.find("2025-03")).to be_present
      expect(described_class.find("2025-02")).to be_nil
      expect(described_class.find("2026-12")).to have_attributes(name: "December 2026 so far")
      expect(described_class.find("2027-01")).to be_nil
      expect(described_class.find("soon")).to be_nil
    end
  end

  describe "#days" do
    it "stops at today" do
      expect(described_class.find("2026").days).to eq(Date.new(2026, 4, 1)..Date.new(2026, 12, 24))
      expect(described_class.find("2026-11").days).to eq(
        Date.new(2026, 11, 1)..Date.new(2026, 11, 30),
      )
    end
  end

  it "only takes real months for the year to start in" do
    expect { SiteSetting.discourse_apim_year_start_month = 13 }.to raise_error(
      Discourse::InvalidParameters,
    )
  end
end
