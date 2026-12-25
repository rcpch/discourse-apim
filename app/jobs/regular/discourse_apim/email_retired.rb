# frozen_string_literal: true

module ::Jobs
  # Tells a customer who doesn't have their key here that it's been turned off, and why
  class DiscourseApimEmailRetired < ::Jobs::Base
    def execute(args)
      idle_check = DiscourseApim::IdleCheck.find_by(id: args[:idle_check_id])
      return if !idle_check&.turned_off?

      DiscourseApim::OwnerMessage.new(
        "retired",
        idle_check.key,
        notice: idle_check.notice,
        owner: nil,
      ).email_customer(idle_check)
    end
  end
end
