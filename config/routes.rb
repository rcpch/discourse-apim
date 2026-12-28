# frozen_string_literal: true

DiscourseApim::Engine.routes.draw do
  get "/" => "dashboard#page"
  get "/dashboard" => "dashboard#index", :defaults => { format: :json }
  get "/dashboard/customers.csv" => "dashboard#export", :defaults => { format: :csv }
  post "/dashboard/refresh" => "dashboard#refresh"
  post "/dashboard/key-searches" => "key_searches#create"
  put "/dashboard/keys/:key_id" => "dashboard#update_key"
  put "/dashboard/keys/:key_id/suspend" => "customer_keys#suspend"
  put "/dashboard/keys/:key_id/reactivate" => "customer_keys#reactivate"
  put "/dashboard/keys/:key_id/replace" => "customer_keys#replace"
  post "/dashboard/keys/:key_id/replacement-request" => "customer_keys#ask_for_replacement"
  delete "/dashboard/keys/:key_id/replacement-request" =>
           "customer_keys#stop_asking_for_replacement"
  put "/dashboard/keys/:key_id/keep" => "customer_keys#keep"
  put "/dashboard/keys/:key_id/retire" => "customer_keys#retire"
  post "/dashboard/idle-checks" => "idle_checks#create"
  post "/dashboard/idle-checks/retire" => "idle_checks#retire_unanswered"
  post "/dashboard/replacement-requests" => "replacements#ask"
  post "/dashboard/replacements" => "replacements#replace_unused"
  get "/dashboard/messages/new" => "messages#new", :defaults => { format: :json }
  post "/dashboard/messages" => "messages#create"
  post "/dashboard/invites" => "owner_invites#bulk_create"
  post "/dashboard/keys/:key_id/invite" => "owner_invites#create"
  delete "/dashboard/keys/:key_id/invite" => "owner_invites#destroy"
  put "/dashboard/plans/:plan_id" => "dashboard#update_plan"
  put "/dashboard/report" => "dashboard#update_report"
  post "/dashboard/report/example" => "dashboard#example_report"
  get "/follow-up" => "follow_ups#page"
  get "/customer-health" => "customer_health#page"
  get "/health-report/organisations.csv" => "customer_health#export", :defaults => { format: :csv }
  get "/usage" => "usage_reports#show"
  get "/api-health" => "api_health#show"

  # Azure's IDs can have dots in them
  get "/reference(/:api(/:endpoint))" => "reference#page",
      :constraints => {
        api: %r{[^/]+},
        endpoint: %r{[^/]+},
      },
      :format => false

  scope defaults: { format: :json } do
    get "/apis" => "reference#show"
    put "/apis" => "reference#update"
    get "/openapi" => "reference#document"

    get "/health-report" => "customer_health#index"
    get "/follow-ups" => "follow_ups#index"
    put "/follow-ups/:id/restore" => "follow_ups#restore"
    post "/follow-ups/:key_id/notes" => "follow_ups#add_note"
    delete "/follow-ups/:id/notes/:note_id" => "follow_ups#remove_note"

    get "/keys" => "keys#index"
    post "/keys" => "keys#create"
    get "/keys/:id" => "keys#show"
    put "/keys/:id" => "keys#update"
    post "/keys/:key_id/try" => "keys#try"
    post "/keys/:key_id/reveal" => "keys#reveal"
    post "/keys/:key_id/replacement" => "keys#start_replacement"
    put "/keys/:key_id/replacement" => "keys#finish_replacement"
    delete "/keys/:id/replacement" => "keys#cancel_replacement"
    post "/keys/:key_id/plan-request" => "plan_requests#create"
    delete "/keys/:key_id/plan-request" => "plan_requests#destroy"
    put "/keys/:key_id/idle-check" => "idle_checks#update"

    put "/reports" => "reports#update"
    post "/reports/example" => "reports#example"
    post "/reports/mailboxes" => "reports#add_mailbox"
    delete "/reports/mailboxes/:id" => "reports#remove_mailbox"
  end
  get "/keys/:id/usage.csv" => "keys#export", :defaults => { format: :csv }

  # Opened from emails, without logging in
  get "/preferences/:token" => "preferences#show", :as => :preferences
  post "/preferences/:token" => "preferences#update"
  get "/unused-keys/:token" => "unused_keys#show"
  post "/unused-keys/:token" => "unused_keys#update"
end

Discourse::Application.routes.draw do
  mount DiscourseApim::Engine, at: "/apim"

  %w[users u].each do |root_path|
    get "#{root_path}/:username/apim" => "users#show",
        :constraints => {
          username: RouteFormat.username,
        }
  end

  # Declared the way core declares its own group pages, as GroupsController#show
  # treats params[:id] as a numeric ID
  %w[groups g].each do |root_path|
    scope path: "#{root_path}/:name", constraints: { name: RouteFormat.username } do
      get "apim" => "groups#show"
    end
  end
end
