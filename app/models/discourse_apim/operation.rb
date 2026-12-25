# frozen_string_literal: true

module DiscourseApim
  # One endpoint of an API, from the definition Azure holds. Admins can give it a better
  # example, which we keep when the rest is updated.
  class Operation < ActiveRecord::Base
    self.table_name = "discourse_apim_operations"

    # Set by whatever sends the request, or by us, as we fill in the key
    OUR_HEADERS = %w[accept authorization content-type content-length host]

    belongs_to :api,
               class_name: "DiscourseApim::Api",
               foreign_key: :api_azure_id,
               primary_key: :azure_id,
               optional: true

    def label
      "#{http_method} #{path}"
    end

    # Azure lets one endpoint cover everything under an address, so we don't know what to call
    def wildcard?
      path.include?("*")
    end

    # The parameters people can fill in
    def inputs
      ours = [*OUR_HEADERS, api&.key_header.to_s.downcase]
      parameters.reject { |p| p["in"] == "header" && ours.include?(p["name"].downcase) }
    end

    # What to send it: { "parameters" => { name => value }, "body" => anything }
    def example
      return custom_example if custom_example

      values =
        inputs.to_h do |parameter|
          [parameter["name"], parameter.fetch("example") { parameter["allowed"]&.first }]
        end
      { "parameters" => values.compact, "body" => request_body&.dig("example") }
    end

    # We only know the types, so the API might not accept the values
    def made_up?
      !custom_example && request_body&.dig("made_up") == true
    end

    # Whether the API is likely to accept the example as it is
    def ready_to_send?
      return true if custom_example
      return false if wildcard? || deprecated || made_up?

      inputs.all? do |parameter|
        !parameter["required"] || example["parameters"].key?(parameter["name"])
      end
    end
  end
end

# == Schema Information
#
# Table name: discourse_apim_operations
#
#  id             :bigint           not null, primary key
#  custom_example :jsonb
#  deprecated     :boolean          default(FALSE), not null
#  description    :text
#  http_method    :string           not null
#  name           :string           not null
#  parameters     :jsonb            not null
#  path           :string           not null
#  position       :integer          not null
#  request_body   :jsonb
#  responses      :jsonb            not null
#  tag            :string
#  try_it         :boolean          default(FALSE), not null
#  created_at     :datetime         not null
#  updated_at     :datetime         not null
#  api_azure_id   :string           not null
#  azure_id       :string           not null
#
# Indexes
#
#  index_discourse_apim_operations_on_api_azure_id_and_azure_id  (api_azure_id,azure_id) UNIQUE
#
