# name: discourse-apim
# about: RCPCH API key management
# version: 0.0.1
# authors: Michael Barton, RCPCH
# url: https://github.com/rcpch/discourse-apim

enabled_site_setting :discourse_apim_enabled

register_asset "stylesheets/user-apim.scss"

register_svg_icon "server"

module ::DiscourseApim
  PLUGIN_NAME = "discourse-apim"
  NOTIFICATION_TYPE = 2871

  def self.configured?
    SiteSetting.discourse_apim_enabled && SiteSetting.discourse_apim_azure_service_name.present? &&
      SiteSetting.discourse_apim_azure_subscription_id.present? &&
      SiteSetting.discourse_apim_azure_resource_group_name.present?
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
end

require_relative "lib/discourse_apim/engine"

after_initialize do
  require_relative "app/controllers/apim_controller.rb"
  require_relative "lib/discourse_apim/time_windows"
  require_relative "services/azure_apim"
  require_relative "services/azure_user_id"
  require_relative "services/subscription_year"
  require_relative "jobs/scheduled/discourse_apim_sync"
  require_relative "jobs/scheduled/discourse_apim_schedule_reports"
  require_relative "jobs/regular/discourse_apim_send_report"
  require_relative "jobs/regular/discourse_apim_send_alert"
  require_relative "jobs/regular/discourse_apim_send_mailbox_confirmation"

  Notification.types[:discourse_apim_alert] = DiscourseApim::NOTIFICATION_TYPE

  Discourse::Application.routes.append do
    # Pages
    %w[users u].each do |root_path|
      get "#{root_path}/:username/apim" => "users#show",
        :constraints => {
          username: RouteFormat.username,
        }
    end

    %w[groups g].each do |root_path|
      # Declare this the same way core declares its nested group pages
      # (activity, manage, etc): GroupsController#show looks the group up
      # by params[:name], and treats params[:id] as a numeric id
      scope path: "#{root_path}/:name", constraints: { name: RouteFormat.username } do
        get "apim" => "groups#show"
      end
    end

    # User API
    #  TODO: isolate this as a Rails engine
    get "/apim/users/:username" => "apim#list_for_user",
    :constraints => {
      username: RouteFormat.username,
    }

    get "/apim/groups/:id" => "apim#list_for_group"

    put "/apim/groups/:id/username" => 'apim#update_username_for_group'
  
    post "/apim/users/:username/products/:product" => 'apim#create_for_user',
      :constraints => {
        username: RouteFormat.username,
      }

    post "/apim/groups/:id/products/:product" => 'apim#create_for_group'
    
    # This is a POST, following the upstream Azure API
    # presumably a protection against XSRF 
    post "/apim/users/:username/products/:product/showCredentials" => 'apim#show_for_user',
      :constraints => {
        username: RouteFormat.username,
      }

    post "/apim/groups/:id/products/:product/showCredentials" => 'apim#show_for_group'

    get "/apim/users/:username/products/:product/usageThisYear" => 'apim#usage_this_year_for_user',
      :constraints => {
        username: RouteFormat.username,
      }

    get "/apim/groups/:id/products/:product/usageThisYear" => 'apim#usage_this_year_for_group'
  end

  register_user_custom_field_type('apim', :json)
  register_group_custom_field_type('apim', :json)
end
