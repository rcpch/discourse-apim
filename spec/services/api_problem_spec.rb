# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::ApiProblem do
  describe "#to_blame_for?" do
    fab!(:api) { DiscourseApim::Api.create!(azure_id: "growth", name: "Growth API") }
    fab!(:apim_key) do
      DiscourseApim::Key.create!(azure_id: "clinic", state: "active", api_azure_id: "growth")
    end

    before { freeze_time Time.utc(2026, 12, 24, 14, 30) }

    def to_blame?
      DiscourseApim::ApiHealth.for([api])["growth"].problem.to_blame_for?(apim_key)
    end

    it "goes by what's gone wrong for that customer since it started" do
      add_api_usage(2)
      add_api_usage(0..1, failed: 50, keys_failed: 4)
      add_errors("clinic", 2, 9, code: 400)
      expect(to_blame?).to eq(false)

      add_errors("clinic", 1, 4, code: 500)
      add_errors("clinic", 0, 2, code: 503)
      add_errors("clinic", 0, 6, code: 400)
      expect(to_blame?).to eq(true)

      # Now it's mostly something they've done
      add_errors("clinic", 0, 1, code: 404)
      expect(to_blame?).to eq(false)
    end

    it "takes no notice of calls where they hung up, which is normal for some systems" do
      add_api_usage(0, failed: 50, keys_failed: 4)
      add_errors("clinic", 0, 90, code: 0)
      expect(to_blame?).to eq(false)

      add_errors("clinic", 0, 1, code: 500)
      expect(to_blame?).to eq(true)
    end

    it "is false if it was a different API" do
      add_api_usage(0, failed: 50, keys_failed: 4)
      add_errors("clinic", 0, 9, api: "maps")

      expect(to_blame?).to eq(false)
    end

    it "is false if it's only slow" do
      add_api_usage(4..60, average_ms: 300)
      add_api_usage(1..3, average_ms: 900)
      add_errors("clinic", 1, 9)

      expect(to_blame?).to eq(false)
    end
  end
end
