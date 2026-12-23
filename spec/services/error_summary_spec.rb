# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::ErrorSummary do
  let(:azure) { FakeAzure.new }
  let(:sid) { "free-customer" }
  let(:earlier) { Time.utc(2026, 12, 22, 14) }

  before do
    freeze_time Time.utc(2026, 12, 22, 14, 30)
    set_up_apim
    azure.add_account("customer", email: "customer@example.org")
    azure.add_account("other", email: "other@example.org")
    azure.add_endpoint("growth", "post", "/calculate", id: "calculate")
  end

  def summary(days: 30)
    described_class.new(Discourse.system_user.guardian, days.days.ago)
  end

  it "puts the most common first, and callers hanging up last" do
    azure.record_error(
      sid,
      earlier,
      0,
      operation: "calculate",
      reason: "ClientConnectionFailure",
      calls: 90,
    )
    azure.record_error(sid, earlier - 2.days, 422, operation: "calculate", calls: 20)
    azure.record_error(sid, earlier - 1.day, 422, operation: "calculate", calls: 5)
    azure.record_error(sid, earlier, 404, reason: "OperationNotFound", calls: 7)
    azure.record_error(sid, earlier - 40.days, 500, operation: "calculate", calls: 99)
    azure.record_error("free-other", earlier, 500, operation: "calculate", calls: 99)
    sync

    problems = summary.by_key([key(sid)])[key(sid).id]
    expect(problems.map { |problem| problem.values_at(:cause, :code, :calls, :endpoint) }).to eq(
      [
        ["invalid", 422, 25, "POST /calculate"],
        ["address", 404, 7, nil],
        ["hung_up", nil, 90, "POST /calculate"],
      ],
    )
    expect(problems.first).to include(api: "Growth API", last_at: earlier - 1.day)
    expect(problems.pluck(:title, :advice).flatten.join).not_to include("ranslation missing")
  end

  it "adds up the whole service" do
    azure.record_error(sid, earlier, 422, operation: "calculate", calls: 2)
    azure.record_error("free-other", earlier, 422, operation: "calculate", calls: 3)
    sync

    expect(summary.all.sole).to include(cause: "invalid", calls: 5, keys: 2)
  end

  it "says if some causes aren't known" do
    sync
    expect(summary.known_from).to be_nil

    PluginStore.set("discourse-apim", "errors_known_from", 10.days.ago.iso8601)
    expect(summary.known_from).to eq(10.days.ago.to_date)
    expect(summary(days: 7).known_from).to be_nil
  end

  it "has an explanation for everything" do
    causes = {
      [403, "QuotaExceeded"] => "limit",
      [429, ""] => "rate",
      [401, "TokenExpired"] => "token",
      [403, "CallerIpNotAllowed"] => "ip",
      [500, "BackendConnectionFailure"] => "unavailable",
      [500, ""] => "fault",
      [418, ""] => "other",
    }
    causes.each do |(code, reason), cause|
      expect(DiscourseApim::CallError.cause(code, reason)).to eq(cause)
    end

    known = DiscourseApim::CallError::REASONS.values + DiscourseApim::CallError::CODES.values
    (known + causes.values).uniq.each do |cause|
      %w[title advice].each do |part|
        expect(I18n.exists?("discourse_apim.causes.#{cause}.#{part}")).to eq(true)
      end
    end
  end
end
