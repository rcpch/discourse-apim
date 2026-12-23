# frozen_string_literal: true

# name: discourse-apim
# about: A developer portal for Azure API Management. Members get keys, see their usage and hear about problems, and your team sees every customer in one dashboard.
# version: 0.1.0
# authors: Michael Barton, Marcus Baw, RCPCH
# url: https://github.com/rcpch/discourse-apim

enabled_site_setting :discourse_apim_enabled

register_asset "stylesheets/apim.scss"

%w[
  key
  gauge-high
  circle-check
  circle-xmark
  circle-pause
  circle-minus
  circle-question
  triangle-exclamation
  moon
  rotate
  download
  book
  paper-plane
  far-circle
  far-pen-to-square
  arrow-up
  arrow-down
].each { |icon| register_svg_icon icon }

module ::DiscourseApim
  PLUGIN_NAME = "discourse-apim"
  NOTIFICATION_TYPE = 2871

  # Which service this is for
  SERVICE_SETTINGS = %i[
    discourse_apim_azure_service_name
    discourse_apim_azure_subscription_id
    discourse_apim_azure_resource_group_name
  ]

  def self.configured?
    SiteSetting.discourse_apim_enabled &&
      SERVICE_SETTINGS.all? { |name| SiteSetting.get(name).present? }
  end

  # Whoever looks after the APIs
  def self.team
    Group.find_by(id: SiteSetting.discourse_apim_team_group)
  end

  def self.owner_name(owner)
    owner.try(:full_name).presence || owner.name.presence || owner.username
  end

  def self.owner_path(owner)
    if owner.is_a?(::Group)
      "/g/#{UrlHelper.encode_component(owner.name)}/apim"
    else
      "/u/#{owner.encoded_username}/apim"
    end
  end

  def self.reference_path(api_id, operation_id = nil)
    [
      "/apim/reference",
      *[api_id, operation_id].compact.map { |id| UrlHelper.encode_component(id) },
    ].join("/")
  end
end

require_relative "lib/discourse_apim/engine"

after_initialize do
  require_relative "lib/discourse_apim/time_windows"
  require_relative "lib/discourse_apim/guardian_extension"
  require_relative "services/azure_apim"
  require_relative "services/azure_user_id"
  require_relative "services/subscription_year"
  require_relative "jobs/scheduled/discourse_apim_sync"
  require_relative "jobs/scheduled/discourse_apim_schedule_reports"
  require_relative "jobs/regular/discourse_apim_send_report"
  require_relative "jobs/regular/discourse_apim_send_alert"
  require_relative "jobs/regular/discourse_apim_send_mailbox_confirmation"

  add_admin_route "discourse_apim.admin_title", "discourse-apim", { use_new_show_route: true }

  Notification.types[:discourse_apim_alert] = DiscourseApim::NOTIFICATION_TYPE

  reloadable_patch { ::Guardian.prepend(DiscourseApim::GuardianExtension) }

  on(:site_setting_changed) do |name|
    DiscourseApim::Sync.start_afresh if DiscourseApim::SERVICE_SETTINGS.include?(name.to_sym)
  end

  add_to_serializer(:site, :apim_configured) { DiscourseApim.configured? }
  add_to_serializer(:site, :can_see_apim_reference) do
    scope.can_see_apim_reference? && DiscourseApim::Api.listed.exists?
  end
  add_to_serializer(:current_user, :can_see_apim_dashboard) { scope.can_see_apim_dashboard? }

  # Most groups have nothing to do with the API, so only show its tab where it's useful
  add_to_serializer(:group_show, :show_apim_keys) do
    DiscourseApim.configured? && scope.can_see_apim_owner?(object) &&
      (scope.is_admin? || DiscourseApim::Key.exists?(group_id: object.id))
  end

  register_user_custom_field_type("apim", :json)
  register_group_custom_field_type("apim", :json)
end
