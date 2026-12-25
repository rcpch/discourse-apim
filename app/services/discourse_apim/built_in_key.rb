# frozen_string_literal: true

module DiscourseApim
  # Every service has this one, for Azure's own test console. It opens every API, so it isn't
  # copied with the rest, or somebody could give it to a customer. We still need to recognise it,
  # so this has as much of a Key as that takes.
  class BuiltInKey
    AZURE_ID = "master"
    STORED_AS = "built_in_key"

    # Always nil, as it isn't anybody's
    attr_reader :id, :owner, :customer

    def azure_id
      AZURE_ID
    end

    def name
      I18n.t("discourse_apim.built_in_key")
    end

    def fingerprints
      stored["fingerprints"] || []
    end

    def fingerprinted_since?(time)
      stored["at"].present? && Time.zone.parse(stored["at"]) >= time
    end

    def remember(secrets)
      @stored = { "fingerprints" => Fingerprints.of_both(secrets), "at" => Time.now.utc.iso8601 }
      PluginStore.set(Sync::STORE, STORED_AS, @stored)
    end

    private

    def stored
      @stored ||= PluginStore.get(Sync::STORE, STORED_AS) || {}
    end
  end
end
