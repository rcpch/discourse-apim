# Lists posts, messages and chats that have a working API key in them, such as ones from
# before the plugin was installed. It never prints a key, and changes nothing anyone can see.
#
# Run it on the server, from the Discourse root:
#
#   bundle exec rails runner plugins/discourse-apim/s/find-posted-keys.rb
#
# Replace any key it finds, as taking it out of the post doesn't help if someone has already
# copied it.

# The same as the plugin looks for in new posts
LONG_WORD = "[[:alnum:]_+/-]{16}"

def report(text, url, note = nil)
  DiscourseApim::KeyGuard
    .find(text)
    .values
    .uniq
    .each do |key|
      @found = true
      owner = DiscourseApim.owner_name(key.owner) if key.owner
      puts [url, key.azure_id, owner, note].compact.join("  ")
    end
end

abort "Fill in the plugin's Azure settings first." if !DiscourseApim.configured?

# The plugin does this a few at a time, so it might not have finished yet
unknown = DiscourseApim::Key.where(fingerprinted_at: nil)
loop do
  before = unknown.count
  DiscourseApim::Fingerprints.new.update
  break if [0, before].include?(unknown.count)
end
if unknown.exists?
  puts "Azure wouldn't show us these keys, so we can't look for them: #{unknown.pluck(:azure_id).join(", ")}"
end

Post.where("raw ~ ?", LONG_WORD).find_each { |post| report(post.raw, post.full_url) }

Topic
  .where("title ~ :word OR featured_link ~ :word", word: LONG_WORD)
  .find_each { |topic| report("#{topic.title} #{topic.featured_link}", topic.url) }

PostRevision
  .joins(:post)
  .where("modifications ~ ?", LONG_WORD)
  .find_each do |revision|
    texts = revision.modifications.values.flatten.grep(String)
    report(texts.join("\n"), revision.post.full_url, "in its edit history")
  end

if defined?(Chat::Message)
  Chat::Message
    .where("message ~ ?", LONG_WORD)
    .find_each { |message| report(message.message, message.full_url) }
end

puts @found ? "Replace the keys above, as people may have copied them." : "No working keys found."
