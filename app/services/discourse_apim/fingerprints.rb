# frozen_string_literal: true

module DiscourseApim
  # Lets us recognise a key without storing it. Keys can be replaced in Azure without us
  # knowing, so this looks at each of them again every day.
  class Fingerprints
    FRESH_FOR = 1.day
    # Each needs its own request to Azure
    AT_ONCE = 100
    MOST_FAILURES = 3
    STORED_CHECK = "fingerprint_check"

    def self.of(secret)
      OpenSSL::HMAC.hexdigest("SHA256", GlobalSetting.safe_secret_key_base, "apim-key:#{secret}")
    end

    # Every key has a spare. This takes what Azure gives us when we ask for one.
    def self.of_both(secrets)
      Key::SLOTS.map { |slot| of(secrets["#{slot}Key"]) }
    end

    def initialize(azure: AzureAPIM.instance)
      @azure = azure
    end

    def update
      start_again if made_differently?
      failures = 0

      stale.each do |key|
        key.remember(@azure.show_api_keys(sid: key.azure_id))
      rescue AzureAPIMError => e
        Rails.logger.warn("discourse-apim: couldn't check #{key.azure_id}: #{e.message}")
        # One might have just been deleted, but any more and it's a problem with Azure
        break if (failures += 1) == MOST_FAILURES
      end
    end

    private

    # In a different order each time, so that ones we can't read don't hold up the rest
    def stale
      keys =
        Key
          .where(fingerprinted_at: nil)
          .or(Key.where(fingerprinted_at: ...FRESH_FOR.ago))
          .order("RANDOM()")
          .limit(AT_ONCE)
      built_in = BuiltInKey.new
      built_in.fingerprinted_since?(FRESH_FOR.ago) ? keys : [built_in, *keys]
    end

    # They depend on the site's own secret, which can change if it moves to another server
    def made_differently?
      PluginStore.get(Sync::STORE, STORED_CHECK) != self.class.of(STORED_CHECK)
    end

    def start_again
      Key.update_all(fingerprints: [], fingerprinted_at: nil)
      PluginStore.remove(Sync::STORE, BuiltInKey::STORED_AS)
      PluginStore.set(Sync::STORE, STORED_CHECK, self.class.of(STORED_CHECK))
    end
  end
end
