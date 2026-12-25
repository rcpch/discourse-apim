# frozen_string_literal: true

module DiscourseApim
  class ApiSummarySerializer < BasicApiSerializer
    attributes :summary, :endpoints, :restricted

    # Some descriptions go on for pages, so this is only the first paragraph
    def summary
      paragraph = Nokogiri::HTML5.fragment(api.description.to_s).at_css("p")
      paragraph&.text&.squish&.truncate(200, separator: " ")
    end

    def endpoints
      @options[:reference].endpoint_count(api)
    end

    def restricted
      @options[:reference].restricted?(api)
    end
  end
end
