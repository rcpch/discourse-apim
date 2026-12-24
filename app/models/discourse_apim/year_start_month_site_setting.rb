# frozen_string_literal: true

require "enum_site_setting"

module DiscourseApim
  class YearStartMonthSiteSetting < ::EnumSiteSetting
    def self.valid_value?(value)
      values.any? { |month| month[:value].to_s == value.to_s }
    end

    def self.values
      _, *names = I18n.t("date.month_names")
      names.map.with_index(1) { |name, number| { name: name, value: number } }
    end
  end
end
