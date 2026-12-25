# frozen_string_literal: true

module DiscourseApim
  class Api < ActiveRecord::Base
    self.table_name = "discourse_apim_apis"

    has_many :operations,
             -> { order(:position) },
             class_name: "DiscourseApim::Operation",
             foreign_key: :api_azure_id,
             primary_key: :azure_id

    # In the reference for everyone who can see it: the ones in plans on offer, unless an
    # admin has chosen otherwise
    def self.listed
      where(listed: true).or(where(listed: nil, azure_id: on_offer))
    end

    def self.on_offer
      Plan.offered.pluck(:api_ids).flatten
    end

    def self.visible_to(guardian)
      return all if guardian.can_see_apim_dashboard?

      theirs =
        (
          if guardian.authenticated?
            where(azure_id: Key.usable_by(guardian.user).flat_map(&:api_ids))
          else
            none
          end
        )
      guardian.can_see_apim_reference? ? listed.or(theirs) : theirs
    end

    # The endpoint to start with: an admin's choice, or else the first that should just work
    def first_operation
      chosen = operations.find_by(azure_id: first_operation_azure_id) if first_operation_azure_id
      chosen || operations.find(&:ready_to_send?) || operations.reject(&:wildcard?).first
    end
  end
end

# == Schema Information
#
# Table name: discourse_apim_apis
#
#  id                       :bigint           not null, primary key
#  base_url                 :string
#  description              :text
#  key_header               :string
#  listed                   :boolean
#  name                     :string           not null
#  version_header           :string
#  version_query            :string
#  created_at               :datetime         not null
#  updated_at               :datetime         not null
#  azure_id                 :string           not null
#  first_operation_azure_id :string
#
# Indexes
#
#  index_discourse_apim_apis_on_azure_id  (azure_id) UNIQUE
#
