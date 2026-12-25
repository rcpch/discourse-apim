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
    CHANNEL = "/apim/keys-checked"
    LATELY = 10.minutes

    def self.of(secret)
      OpenSSL::HMAC.hexdigest("SHA256", GlobalSetting.safe_secret_key_base, "apim-key:#{secret}")
    end

    # Every key has a spare. This takes what Azure gives us when we ask for one.
    def self.of_both(secrets)
      Key::SLOTS.map { |slot| of(secrets["#{slot}Key"]) }
    end

    # So a key we don't recognise isn't one that works
    def self.all_checked_lately?
      checked_at = Sync.stored_time("keys_checked_at")
      checked_at.present? && checked_at > LATELY.ago
    end

    def initialize(azure: AzureApim.instance)
      @azure = azure
    end

    # Returns whether it could read them all
    def update(fresh_for: FRESH_FOR, at_once: AT_ONCE)
      start_again if made_differently?
      failures = 0

      stale(fresh_for.ago, at_once).each do |key|
        key.remember(@azure.show_api_keys(sid: key.azure_id))
      rescue AzureApim::Error => e
        # It's just been deleted
        next if e.code == "ResourceNotFound"

        Rails.logger.warn("discourse-apim: couldn't check #{key.azure_id}: #{e.message}")
        break if (failures += 1) == MOST_FAILURES
      end

      failures.zero?
    end

    # For when somebody's waiting to know if one of them is theirs
    def update_all
      update(fresh_for: LATELY, at_once: nil).tap do |worked|
        PluginStore.set(Sync::STORE, "keys_checked_at", Time.now.utc.iso8601) if worked
      end
    end

    private

    # In a different order each time, so that ones we can't read don't hold up the rest
    def stale(since, at_once)
      keys =
        Key
          .where(fingerprinted_at: nil)
          .or(Key.where(fingerprinted_at: ...since))
          .order("RANDOM()")
          .limit(at_once)
      built_in = BuiltInKey.new
      built_in.fingerprinted_since?(since) ? keys : [built_in, *keys]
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
