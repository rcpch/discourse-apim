# Read-only report to run on the forum BEFORE deploying the change to how Azure
# user IDs are matched. It works with the version of the plugin already deployed.
#
# It lists accounts sharing an ID (whose keys may have been seen by someone else)
# and accounts that will no longer see the keys they see today. It shows Discourse
# usernames and group names, but no email addresses or keys.
#
#   rails runner /path/to/check-azure-user-ids.rb

azure_users =
  AzureAPIM.instance.request(Net::HTTP::Get, "users", follow_pages: true).index_by { |u| u["name"] }

derive = ->(text) { text.gsub(/[^A-Z,a-z]+/, "-") }

read = ->(model, key) do
  model
    .where(name: "apim")
    .pluck(key, :value)
    .filter_map do |owner_id, value|
      id = JSON.parse(value)["username"]
      [owner_id, id] if id.present?
    end
end

report = ->(label, rows, name_of, is_theirs) do
  shared = rows.group_by(&:last).select { |_, r| r.size > 1 }
  in_use = rows.select { |_, id| azure_users.key?(id) }
  lose = in_use.reject { |owner_id, id| is_theirs.call(owner_id, id, shared.key?(id)) }

  puts "#{label}: #{rows.size} with an ID, #{in_use.size} of those with an Azure account"
  puts "  IDs shared by more than one: #{shared.size}"
  shared.each do |id, r|
    state = azure_users.key?(id) ? "HAS AN AZURE ACCOUNT" : "no Azure account, so nothing exposed"
    puts "    #{id}: #{r.map { |owner_id, _| name_of.call(owner_id) }.join(", ")} (#{state})"
  end
  puts "  Will lose access to the keys they see now: #{lose.size}"
  lose.each { |owner_id, id| puts "    #{name_of.call(owner_id)} (#{id})" }
  puts
end

users = User.where(id: UserCustomField.where(name: "apim").select(:user_id)).index_by(&:id)
groups = Group.where(id: GroupCustomField.where(name: "apim").select(:group_id)).index_by(&:id)

report.call(
  "Users",
  read.call(UserCustomField, :user_id),
  ->(id) { users[id]&.username || "deleted user #{id}" },
  ->(owner_id, id, _shared) do
    azure_users[id].dig("properties", "email").to_s.casecmp?(users[owner_id]&.email.to_s)
  end,
)

report.call(
  "Groups",
  read.call(GroupCustomField, :group_id),
  ->(id) { groups[id]&.name || "deleted group #{id}" },
  ->(owner_id, id, shared) do
    group = groups[owner_id]
    next false unless group
    next true if id != derive.call(group.name) && !shared

    details = azure_users[id]["properties"]
    details["firstName"] == group.name && details["lastName"] == "discourse group"
  end,
)
