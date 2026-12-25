# frozen_string_literal: true

module DiscourseApim
  # Takes API keys out of what people write before it's saved, so that nobody else sees them
  class KeyGuard
    # Azure's keys are 32 letters and numbers, but people can choose their own. Anything short
    # is more likely to be a word. Addresses have some of the same punctuation in them, so
    # this looks for keys both with and without it.
    CANDIDATES = [/[A-Za-z0-9]{16,}/, /[\w-]{16,}/, %r{[\w+/-]{16,}=*}]

    def self.on?
      DiscourseApim.configured? && SiteSetting.discourse_apim_remove_posted_keys
    end

    # Yields the text without its keys, if there were any. "before" is what it used to say, as
    # people could already have seen a key that was in there.
    def self.check(record, text, before: nil, &)
      new(record, text.to_s, before.to_s).check(&) if on?
    end

    # For a post's history, which has its own copy of what it says now and what it used to say
    def self.clean(value)
      case value
      when String
        remove(value, find(value))
      when Array
        value.map { |item| clean(item) }
      when Hash
        value.transform_values { |item| clean(item) }
      else
        value
      end
    end

    # { key itself => our record of it, which is a BuiltInKey if it's Azure's own }
    def self.find(text)
      candidates =
        CANDIDATES
          .flat_map { |pattern| text.scan(pattern) }
          .uniq
          .index_by { |candidate| Fingerprints.of(candidate) }
      return {} if candidates.empty?

      [
        BuiltInKey.new,
        *Key.where("fingerprints && ARRAY[?]::varchar[]", candidates.keys),
      ].each_with_object({}) do |key, found|
        candidates.slice(*key.fingerprints).each_value { |secret| found[secret] = key }
      end
    end

    def self.remove(text, found)
      return text if found.empty?

      removed = I18n.t("discourse_apim.key_removed", locale: SiteSetting.default_locale)
      text.gsub(Regexp.union(found.keys)) { removed }
    end

    def initialize(record, text, before)
      @record = record
      @text = text
      @before = before
    end

    def check
      found = self.class.find(@text)
      return if found.empty?

      yield self.class.remove(@text, found)

      # Until then it doesn't have an address, and might not be saved at all
      DB.after_commit { found.each { |secret, key| report(key, secret) } }
    end

    private

    # Whoever posted it always hears, as we've changed what they wrote
    def report(key, secret)
      seen = @before.include?(secret)
      poster = find_poster(seen)
      tell(poster, key, seen) if poster&.human? && !poster.staged?
      return tell_team_about_built_in(key, poster, seen) if key.is_a?(BuiltInKey)

      fingerprint = Fingerprints.of(secret)
      details = {
        "at" => Time.now.utc.iso8601,
        "fingerprint" => fingerprint,
        "seen" => seen,
        "user_id" => poster&.id,
      }
      # Nobody else needs telling more than once a day
      alert = Alert.raise_once(key, "leaked", "#{Date.current.iso8601} #{fingerprint}", details)
      return if !alert

      alert.deliver
      TeamNotice.tell(alert.wording, key, by: poster)
    end

    # Once a day too, but there's no customer to tell, or anything to keep an alert with
    def tell_team_about_built_in(key, poster, seen)
      return if !Discourse.redis.set("apim-built-in-key-posted", 1, ex: 1.day.to_i, nx: true)
      TeamNotice.tell(seen ? "leaked_seen" : "leaked", key, by: poster)
    end

    # If it was already there, whoever has just edited it might not be who posted it. For posts
    # waiting to be approved, it's who wrote them.
    def find_poster(seen)
      id = @record.try(:last_editor_id) if !seen
      id ||= @record.try(:user_id) || @record.try(:target_created_by_id)
      User.find_by(id: id || @record.try(:invited_by_id))
    end

    def tell(poster, key, seen)
      theirs = poster.guardian.can_see_apim_owner?(key.owner)
      # To have Azure's own, they must be able to get into Azure
      can_replace = theirs || key.is_a?(BuiltInKey)
      notice = {
        notification_type: Notification.types[:discourse_apim_alert],
        user_id: poster.id,
        high_priority: true,
        data: {
          kind: seen && can_replace ? "leaked_seen" : "leaked_by_you",
          key_name: key.name,
          path: theirs ? DiscourseApim.owner_path(key.owner) : path,
        }.to_json,
      }

      # It could be in a topic's title as well as its first post
      return if Notification.exists?(**notice, created_at: 1.minute.ago..)
      Notification.create!(notice)
    end

    def path
      return "/my/invited/pending" if @record.is_a?(Invite)

      record = @record.try(:is_first_post?) ? @record.topic : @record
      record.try(:relative_url) || record.try(:url) || "/my/activity/pending"
    end
  end
end
