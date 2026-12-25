# frozen_string_literal: true

module DiscourseApim
  # Two keys whose calls mostly come from the same places, so they're probably one customer's.
  # Azure compares them, and never tells us where those places are.
  class Match < ActiveRecord::Base
    self.table_name = "discourse_apim_matches"

    CHECK_EVERY = 1.day
    LOOK_BACK = 1.year

    # Returns whether it checked
    def self.update_from_azure(azure: AzureApim.instance, now: Time.now.utc)
      checked_at = Sync.stored_time("matches_checked_at")
      return false if checked_at && checked_at > now - CHECK_EVERY

      # It can be a lot of work for a busy service, so if it fails, leave it until tomorrow
      PluginStore.set(Sync::STORE, "matches_checked_at", now.iso8601)
      store(azure.matching_keys(from: now - LOOK_BACK))
      true
    rescue AzureApim::Error => e
      Rails.logger.warn("discourse-apim: could not compare where calls come from: #{e.message}")
      false
    end

    # For when a site stops comparing them
    def self.forget
      PluginStore.remove(Sync::STORE, "matches_checked_at") if delete_all > 0
    end

    def self.store(pairs)
      ids = Key.pluck(:azure_id, :id).to_h
      rows =
        pairs.filter_map do |pair|
          key_id, other_key_id = ids.values_at(pair["key"], pair["other"])
          { key_id:, other_key_id:, share: pair["share"] } if key_id && other_key_id
        end

      transaction do
        delete_all
        insert_all!(rows) if rows.any?
      end
    end
    private_class_method :store
  end
end

# == Schema Information
#
# Table name: discourse_apim_matches
#
#  id           :bigint           not null, primary key
#  share        :float            not null
#  created_at   :datetime         not null
#  updated_at   :datetime         not null
#  key_id       :bigint           not null
#  other_key_id :bigint           not null
#
# Indexes
#
#  index_discourse_apim_matches_on_key_id_and_other_key_id  (key_id,other_key_id) UNIQUE
#
