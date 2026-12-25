# frozen_string_literal: true

RSpec.describe DiscourseApim::Joining do
  it "puts pieces together the way the language does, without blank ones" do
    expect(described_class.list("one", nil, "two", "", "three")).to eq("one, two, three")
    expect(described_class.sentences(nil, "Two.")).to eq("Two.")
    expect(described_class.labelled(nil, "Why")).to eq("Why")
    expect(described_class.sentences(nil)).to be_nil

    TranslationOverride.upsert!("en", "discourse_apim.joining.sentences", "%{first}%{second}")
    expect(described_class.sentences("一。", "二。")).to eq("一。二。")
  end
end
