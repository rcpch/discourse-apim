# frozen_string_literal: true

RSpec.describe DiscourseApim::TimezoneSettingValidator do
  it "only allows timezones that exist" do
    SiteSetting.discourse_apim_timezone = "Europe/London"

    ["Europe/Lundon", "GMT+25", ""].each do |name|
      expect { SiteSetting.discourse_apim_timezone = name }.to raise_error(
        Discourse::InvalidParameters,
        /name of a timezone/,
      )
    end
    expect(SiteSetting.discourse_apim_timezone).to eq("Europe/London")
  end
end
