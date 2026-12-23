# frozen_string_literal: true

module ::Jobs
  # For the dashboard's refresh button, as Azure can take longer than a web request can
  class DiscourseApimRefresh < ::Jobs::Base
    def execute(_args)
      DiscourseApim::Sync.run if DiscourseApim.configured?
    end
  end
end
