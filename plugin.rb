# frozen_string_literal: true

# name: discourse-apim
# about: A developer portal for Azure API Management. Members get keys, see their usage and hear about problems, and your team sees every customer in one dashboard.
# version: 0.1.0
# authors: Michael Barton, Marcus Baw, RCPCH
# url: https://github.com/rcpch/discourse-apim
# required_version: 2026.11.0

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
  print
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
require_relative "lib/discourse_apim/client_secret_validator"
require_relative "lib/discourse_apim/gateway_url_validator"
require_relative "lib/discourse_apim/timezone_setting_validator"
# In production, everything in app/ is loaded before the block below runs
require_relative "services/azure_apim"

after_initialize do
  require_relative "lib/discourse_apim/time_windows"
  require_relative "lib/discourse_apim/guardian_extension"
  require_relative "lib/discourse_apim/mcp_tools"
  require_relative "services/azure_user_id"
  require_relative "services/subscription_year"
  require_relative "jobs/scheduled/discourse_apim_sync"
  require_relative "jobs/scheduled/discourse_apim_schedule_reports"
  require_relative "jobs/regular/discourse_apim_ask_if_needed"
  require_relative "jobs/regular/discourse_apim_check_keys"
  require_relative "jobs/regular/discourse_apim_email_retired"
  require_relative "jobs/regular/discourse_apim_message_customer"
  require_relative "jobs/regular/discourse_apim_message_owner"
  require_relative "jobs/regular/discourse_apim_retire_keys"
  require_relative "jobs/regular/discourse_apim_send_report"
  require_relative "jobs/regular/discourse_apim_send_alert"
  require_relative "jobs/regular/discourse_apim_send_mailbox_confirmation"

  add_admin_route "discourse_apim.admin_title", "discourse-apim", { use_new_show_route: true }

  reloadable_patch do
    ::Notification.types[:discourse_apim_alert] = DiscourseApim::NOTIFICATION_TYPE
  end

  register_reviewable_type ReviewableApimPlanRequest

  reloadable_patch { ::Guardian.prepend(DiscourseApim::GuardianExtension) }

  on(:site_setting_changed) do |name|
    DiscourseApim::Sync.start_afresh if DiscourseApim::SERVICE_SETTINGS.include?(name.to_sym)
  end

  on(:user_first_logged_in) do |user|
    if DiscourseApim.configured?
      DiscourseApim::Key::GiveToInvitee.call(params: { user_id: user.id })
    end
  end

  # Wherever people can write something that others will read. Emails, edits and anything
  # that comes through the API all end up here too.
  add_model_callback(:post, :before_save, prepend: true) do
    if raw_changed?
      DiscourseApim::KeyGuard.check(self, raw, before: raw_was) { |text| self.raw = text }
    end
  end
  add_model_callback(:topic, :before_save, prepend: true) do
    if title_changed?
      DiscourseApim::KeyGuard.check(self, title, before: title_was) { |text| self.title = text }
    end
    # Pasting an address in as a title sets this as well. It's no use without the key.
    if featured_link_changed?
      DiscourseApim::KeyGuard.check(self, featured_link, before: featured_link_was) do
        self.featured_link = nil
      end
    end
  end
  add_model_callback(:reviewable_queued_post, :before_save, prepend: true) do
    if payload_changed?
      %w[title raw].each do |name|
        DiscourseApim::KeyGuard.check(self, payload[name]) { |text| payload[name] = text }
      end
    end
  end
  add_model_callback(:invite, :before_save, prepend: true) do
    if custom_message_changed?
      DiscourseApim::KeyGuard.check(self, custom_message, before: custom_message_was) do |text|
        self.custom_message = text
      end
    end
  end
  add_model_callback(:post_revision, :before_save, prepend: true) do
    self.modifications = DiscourseApim::KeyGuard.clean(modifications) if DiscourseApim::KeyGuard.on?
  end
  if defined?(::Chat::Message)
    add_model_callback("Chat::Message", :before_save, prepend: true) do
      if message_changed?
        DiscourseApim::KeyGuard.check(self, message, before: message_was) do |text|
          self.message = text
          # Chat has already made these from what they wrote
          cook
          self.excerpt = build_excerpt
        end
      end
    end
  end

  add_to_serializer(:site, :apim_configured) { DiscourseApim.configured? }
  add_to_serializer(:site, :can_see_apim_reference) do
    scope.can_see_apim_reference? && DiscourseApim::Api.listed.exists?
  end
  add_to_serializer(:current_user, :can_see_apim_dashboard) { scope.can_see_apim_dashboard? }

  # For your team, beside what customers write
  add_to_serializer(
    :topic_view,
    :apim_customer,
    include_condition: -> { scope.can_see_apim_dashboard? },
  ) { DiscourseApim::CustomerSummary.for_topic(scope, object.topic).as_json }
  add_to_serializer(
    :user_card,
    :apim_customer,
    include_condition: -> { scope.can_see_apim_dashboard? },
  ) { DiscourseApim::CustomerSummary.for_user(scope, object).as_json }

  # Most groups have nothing to do with the API, so only show its tab where it's useful
  add_to_serializer(:group_show, :show_apim_keys) do
    DiscourseApim.configured? && scope.can_see_apim_owner?(object) &&
      (scope.is_admin? || DiscourseApim::Key.exists?(group_id: object.id))
  end

  DiscourseApim::McpTools.register(self)

  register_user_custom_field_type("apim", :json)
  register_group_custom_field_type("apim", :json)
end
