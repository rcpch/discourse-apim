# frozen_string_literal: true

module DiscourseApim
  # Calls made with one key in one UTC day or hour. There's no row if there were none.
  class Usage < ActiveRecord::Base
    self.table_name = "discourse_apim_usages"

    # Azure's groupings, from the status codes each covers
    COUNTS = {
      "success" => "callCountSuccess",
      "blocked" => "callCountBlocked", # 401, 403 and 429
      "failed" => "callCountFailed", # 400 and 5xx
      "other" => "callCountOther", # everything else, such as 404 and 422
    }
    TOTAL = "success + blocked + failed + other"
    REJECTED = "blocked + failed + other"
    HOURLY_RETENTION = 40.days

    belongs_to :key, class_name: "DiscourseApim::Key"

    scope :daily, -> { where(hourly: false) }
    scope :hourly, -> { where(hourly: true) }
    scope :between, ->(from, to) { where(starts_at: from...to) }

    def self.calls
      sum(Arel.sql(TOTAL)).to_i
    end

    def self.rejected
      sum(Arel.sql(REJECTED)).to_i
    end

    # For a grouped query
    def self.calls_by_group
      sum(Arel.sql(TOTAL))
    end
  end
end
