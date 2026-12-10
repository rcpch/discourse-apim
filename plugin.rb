# name: discourse-apim
# about: RCPCH API key management
# version: 0.0.1
# authors: Michael Barton, RCPCH
# url: https://github.com/rcpch/discourse-apim

register_asset "stylesheets/user-apim.scss"

register_svg_icon "server"

after_initialize do
  require_relative "app/controllers/apim_controller.rb"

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
