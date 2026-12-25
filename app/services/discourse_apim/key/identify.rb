# frozen_string_literal: true

module DiscourseApim
  # Says whose key somebody on your team has pasted in, and whether it still works
  class Key::Identify
    include Service::Base

    params do
      attribute :api_key, :string

      validates :api_key, presence: true, length: { maximum: 1000 }
    end

    policy :can_see_dashboard
    model :key, optional: true
    only_if(:recognised) { step :read_again }
    model :status
    only_if(:not_sure) { step :check_every_key }

    private

    def can_see_dashboard(guardian:)
      guardian.can_see_apim_dashboard?
    end

    def fetch_key(params:)
      KeyGuard.find(params.api_key).values.first
    end

    def recognised(key:)
      key.present?
    end

    # It could have been replaced in Azure since we last looked, or deleted
    def read_again(key:)
      key.remember(AzureApim.instance.show_api_keys(sid: key.azure_id))
    rescue AzureApim::Error => e
      raise if e.code != "ResourceNotFound"
      key.update!(fingerprints: [])
    end

    def fetch_status(params:, key:)
      if !key
        Fingerprints.all_checked_lately? ? "unknown" : "checking"
      elsif fetch_key(params:)&.azure_id != key.azure_id
        key.is_a?(BuiltInKey) ? "unknown" : "replaced"
      elsif key.is_a?(BuiltInKey)
        "built_in"
      else
        key.active? ? "works" : "turned_off"
      end
    end

    def not_sure(status:)
      status == "checking"
    end

    def check_every_key
      Jobs.enqueue(Jobs::DiscourseApim::CheckKeys)
    end
  end
end
