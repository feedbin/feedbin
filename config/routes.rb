require "sidekiq/web"

Rails.application.routes.draw do
  constraints subdomain: "api" do
    namespace :api, path: nil do
      namespace :v1 do
        match "*path", to: "api#gone", via: :all
      end
    end
  end

  constraints subdomain: "api" do
    namespace :api, path: nil do
      namespace :public do
        namespace :v1 do
          resources :feeds, only: :show
        end
      end

      namespace :podcasts do
        namespace :v1 do
          resources :feeds, only: :show
          resources :subscriptions, only: [:index, :create, :update, :destroy]
          namespace :queued_entries do
            resource :bulk, controller: :bulk, only: [:update]
          end
          resources :queued_entries, only: [:index, :create, :update, :destroy]
          resources :playlists, only: [:index, :create, :update, :destroy]
          post :authentication, to: "authentication#index"
        end
      end

      namespace :v2 do
        resources :feeds, only: [:show] do
          resources :entries, only: [:index, :show], controller: :feeds_entries
        end

        resources :entry_counts, only: [] do
          collection do
            get :post_frequency
          end
        end

        resources :actions, only: [:index, :create, :update] do
          member do
            get :results
          end
          collection do
            get :results_watch
          end
        end

        resources :devices, only: [:create] do
          collection do
            get :ios_test
            get :safari_test
          end
        end

        resources :users, only: [:create] do
          collection do
            get :info
            patch :update
            delete :destroy
          end
        end

        resources :tags, only: [:index] do
          collection do
            post :update
            delete :destroy
          end
        end

        resources :imports, only: [:index, :create, :show]
        resources :subscriptions, only: [:index, :show, :create, :destroy, :update]

        resources :favicons, only: [:index]
        resources :icons, only: [:index]
        resources :taggings, only: [:index, :show, :create, :destroy]
        resources :recently_read_entries, only: [:index, :create]
        resources :in_app_purchases, only: [:create]
        resources :suggested_categories, only: [:index]
        resources :authentication_tokens, only: [:create]

        resources :entries, only: [:index, :show] do
          member do
            get :text
            get :watch
          end
        end
        resources :suggested_feeds, only: [:index] do
          member do
            post :subscribe
            delete :unsubscribe
          end
        end

        resources :pages, only: [:create, :destroy]

        get :authentication, to: "authentication#index"

        post "subscriptions/:id/update", to: "subscriptions#update"

        resources :unread_entries, only: [:index, :show, :create]
        delete "unread_entries", to: "unread_entries#destroy"
        put "unread_entries", to: "unread_entries#create"
        post "unread_entries/delete", to: "unread_entries#destroy"

        resources :starred_entries, only: [:index, :show, :create]
        delete "starred_entries", to: "starred_entries#destroy"
        put "starred_entries", to: "starred_entries#create"
        post "starred_entries/delete", to: "starred_entries#destroy"

        resources :updated_entries, only: [:index]
        delete "updated_entries", to: "updated_entries#destroy"
        post "updated_entries/delete", to: "updated_entries#destroy"

        resources :saved_searches, only: [:index, :show, :create, :destroy, :update]
        post "saved_searches/:id/update", to: "saved_searches#update"
      end

      namespace :v3 do
        namespace :entries do
          resource :state, only: :create
        end
        resources :entries, only: [:index]
        resources :tokens, only: [:index, :destroy]
        get "subscriptions.opml", to: "subscriptions/exports#show", format: false
        # POST keeps feed passwords out of URLs.
        post "subscriptions/new", to: "subscriptions#new"
        resources :subscriptions, only: [:index, :show, :create, :update, :destroy] do
          put :tags, to: "subscriptions/tags#update", on: :member
        end
        namespace :feeds do
          resource :lookup, only: :show
        end
        resources :feeds, only: [:index, :show] do
          resources :entries, only: :index, module: :feeds
        end
        resources :tags, only: [:index, :update, :destroy]
        get "search", to: "search#index"
        resources :saved_searches, only: [:index, :create, :update, :destroy]
        namespace :newsletters do
          # POST, as subscriptions/new is: a proposal, with the prefix in the body.
          post "addresses/new", to: "addresses#new"
          resources :addresses, only: [:index, :create, :update]
          resources :senders, only: [:index, :update]
        end
        namespace :actions do
          resource :preview, only: :create
        end
        resources :actions, only: [:index, :create, :update, :destroy] do
          resources :entries, only: :index, module: :actions
        end
        resources :share_services, only: [:index, :update, :destroy] do
          scope module: :share_services do
            resource :authorization, only: :create
            resources :shares, only: :create
          end
        end
        resources :custom_share_services, only: [:index, :create, :update, :destroy]
        resources :playlists, only: [:index, :create, :update, :destroy]
        resources :devices, only: [:create, :destroy]
        resources :imports, only: [:index, :create, :show, :destroy] do
          scope module: :imports do
            resource :replacement, only: :create
            resource :progress, only: :show
            resources :items, only: [] do
              resource :replacement, only: :create, module: :items
            end
          end
        end
        namespace :fixable_feeds do
          # Replace All: every fixable feed not ignored, in the background.
          resource :replacement, only: :create, controller: "bulk_replacements"
        end
        resources :fixable_feeds, only: [:index, :destroy] do
          resource :replacement, only: :create, module: :fixable_feeds
        end
        resources :pages, only: [:create, :destroy]
        resource :account, only: [:show, :update, :destroy], controller: "account" do
          scope module: :account do
            resources :store_subscriptions, only: :create
            resources :payments, only: :index
          end
        end
        resources :collections, only: :index do
          scope module: :collections do
            resource :ids, only: :show
            resource :export, only: :create
            resources :entries, only: [:index, :create, :update, :destroy]
            resource :entries, only: [:update, :destroy], controller: "bulk_entries", as: :bulk_entries
          end
        end

        match "/", to: "api#not_found", via: :all
        match "*path", to: "api#not_found", via: :all
      end
    end
  end

  constraints subdomain: "api" do
    match "/", to: "errors#not_found", via: :head
    get "/", to: redirect(status: 302) { |_params, request|
      Rails.application.routes.url_helpers.root_url(
        host: request.domain,
        protocol: request.protocol,
        port: request.port
      )
    }
    match "*path", to: "errors#not_found", via: :all
  end

  root to: "site#index"

  use_doorkeeper do
    controllers authorizations: "oauth/authorizations"
    skip_controllers :applications, :authorized_applications, :token_info
  end
  resource :session, only: :destroy, module: :oauth, path: "oauth/session", as: :oauth_session
  resource :registration, only: [:new, :create], module: :oauth, path: "oauth/registration", as: :oauth_registration

  mount StripeEvent::Engine, at: "/stripe"

  constraints lambda { |request| AuthConstraint.admin?(request) } do
    mount Sidekiq::Web, at: "/sidekiq"
  end

  constraints lambda { |request| Rails.env.development? || Rails.env.test? } do
    get :auto_sign_in, to: "site#auto_sign_in"
    get :onboarding, to: "onboarding#show"
    post "oauth/development_token", to: "oauth/development_tokens#create"
    # Feeds to test the apps with: a basic auth one (feedbin / basic-auth).
    get "dev/feeds/basic_auth", to: "development/feeds#basic_auth"
  end

  get :health_check, to: proc { |env| [200, {}, ["OK"]] }
  get :version, to: proc { |env| [200, {}, [File.read("REVISION")]] }
  get :subscribe, to: "site#subscribe"
  get :service_worker, to: "site#service_worker"
  get "manifest/:theme", to: "site#manifest", as: "manifest"

  get "bookmarklet/:cache_buster", to: "bookmarklet#script", as: "bookmarklet"

  match "/404", to: "errors#not_found", via: :all
  get "/starred/:starred_token", to: "starred_entries#index", as: "starred"
  post "/starred/export", to: "starred_entries#export"

  get :signup, to: "users#new", as: "signup"
  get :login, to: "sessions#new", as: "login"
  delete :logout, to: "sessions#destroy", as: "logout"

  get ".well-known/apple-app-site-association", to: "well_known#apple_site_association"
  get ".well-known/assetlinks.json", to: "well_known#android_asset_links", format: false
  get ".well-known/apple-developer-merchantid-domain-association", to: "well_known#apple_pay"
  get ".well-known/change-password", to: "well_known#change_password"

  # WebSub
  get  "web_sub/:id/:signature", as: :web_sub_verify,  to: "web_sub#verify"
  post "web_sub/:id/:signature", as: :web_sub_publish, to: "web_sub#publish"

  resource :app, only: [] do
    member do
      get :login
      get :redirect
    end
  end

  resources :newsletters, only: :create
  resources :tags, only: [:index, :show, :update, :destroy, :edit]
  resources :billing_events, only: [:show]
  resources :in_app_purchases, only: [:show]
  resources :app_store_notifications, only: [:show]
  resources :password_resets, only: [:new, :create, :edit, :update]
  resources :sharing_services, path: "settings/sharing", only: [:index, :create, :update, :destroy]
  resources :actions, path: "settings/actions", only: [:index, :create, :new, :update, :destroy, :edit]
  resources :mutes, only: [:index, :create, :destroy]
  resources :devices, only: [:create]
  resources :account_migrations, path: "settings/account_migrations", only: [:index] do
    member do
      patch :start
    end
  end
  resources :fix_feeds, path: "settings/subscriptions/fix", only: [:index, :update, :destroy] do
    member do
      delete :destroy_subscription
    end
    collection do
      post :replace_all
    end
  end
  resources :saved_searches, only: [:show, :update, :destroy, :create, :edit, :new] do
    collection do
      get :count
    end
  end

  resources :public_settings, only: [] do
    member do
      get :email_unsubscribe
    end
    collection do
      get :account_closed
    end
  end

  resources :sessions, only: [:new, :create, :destroy] do
    collection do
      get :refresh
    end
  end

  resources :supported_sharing_services, only: [:create, :destroy, :update] do
    member do
      get :oauth_response
      get :oauth2_response
      get :autocomplete
      match "share/:entry_id", to: "supported_sharing_services#share", as: :share, via: [:get, :post]
    end
  end

  resources :subscriptions, only: [:index, :edit, :create, :destroy, :update] do
    member do
      delete :destroy_from_feed
      patch :toggle_mute
    end
  end

  resources :embeds, only: [] do
    collection do
      get :twitter
      get :instagram
      get :iframe
    end
  end

  resources :users, id: /.*/, only: [:new, :create, :update, :destroy] do
    member do
      patch :settings_update, controller: :settings
      patch :view_settings_update, controller: :settings
      patch :format, controller: :settings
    end
  end

  resources :feeds, only: [:update] do
    patch :rename
    resources :entries, only: [:index], controller: :feeds_entries
    collection do
      get :auto_update
      post :search
    end
    member do
      get :pages, to: "pages_entries#index"
    end
  end

  resources :entries, only: [:show, :index, :destroy] do
    member do
      post :unread_entries, to: "unread_entries#update"
      post :starred_entries, to: "starred_entries#update"
      post :mark_as_read, to: "entries#mark_as_read"
      post :recently_read, to: "recently_read_entries#create"
      post :recently_played, to: "recently_played_entries#create"
      get :push_view
      get :newsletter
    end
    collection do
      get :starred
      get :unread
      get :preload
      get :search
      get :recently_read, to: "recently_read_entries#index"
      get :recently_played, to: "recently_played_entries#index"
      get :updated, to: "updated_entries#index"
      post :mark_all_as_read
      post :mark_direction_as_read
    end
  end

  get :settings, to: "settings#index"
  namespace :settings do
    resources :subscriptions, only: [:index, :edit, :destroy, :update] do
      collection do
        patch :update_multiple
      end
      member do
        post :refresh_favicon
        patch :newsletter_senders
      end
    end

    resource :newsletters, only: [:show] do
      scope module: "newsletters" do
        resources :addresses, only: [:new, :create, :show, :update, :destroy] do
          member do
            patch :activate
          end
          collection do
            get :inactive
          end
        end
        resources :senders, only: [:index, :update]
      end
    end

    get :newsletters_pages, to: redirect("/settings/newsletters")

    resources :imports, only: [:create, :show, :destroy] do
      member do
        post :replace_all
      end
    end

    resources :import_items, only: [:update]

    resources :api_authorizations, path: "api/authorizations", only: :destroy
    resources :api_applications, path: "api", only: [:index, :new, :create, :show, :edit, :update] do
      resources :tokens, controller: "api_tokens", only: [:create, :destroy]
      resource :logo, controller: "api_application_logos", only: :destroy
    end

    get :import_export, to: "imports#index"

    get :billing, to: "billings#index"
    resource :billing, only: [] do
      collection do
        get :edit
        get :payment_history
        get :payment_details
        get :authenticate
        post :create_setup_intent
        post :update_credit_card
        post :update_plan
      end
    end

    get :account
    get :appearance
    post :now_playing
    post :audio_panel_size
  end

  post "settings/sticky/:feed_id", as: :settings_sticky, to: "settings#sticky"
  post "settings/subscription_view_mode/:feed_id", as: :settings_subscription_view_mode, to: "settings#subscription_view_mode"

  resources :microposts, only: [] do
    member do
      get :thread
    end
  end

  resources :recently_read_entries, only: [] do
    collection do
      delete :destroy_all
    end
  end

  resources :queued_entries, only: [:index]

  resources :recently_played_entries, only: [] do
    collection do
      delete :destroy_all
      get :progress
    end
  end

  resources :extracts, only: [] do
    member do
      get :entry
    end
    collection do
      get :modal
      get :cache
    end
  end

  # The icon proxy's path, kept so its signed URLs and the CDN's cache of them
  # stay valid.
  get "files/icons/:signature/:url", to: "twitter_avatars#show", as: :twitter_avatar

  match "pages",          to: "pages#create",          via: :post
  match "pages",          to: "pages#options",         via: :options
  match "pages_internal", to: "pages_internal#create", via: :post

  namespace :extension do
    namespace :v1 do
      match "authentication",       to: "authentication#index", via: :post
      match "pages",                to: "pages#create",         via: :post
      match "subscriptions/new",    to: "subscriptions#new",    via: :post
      match "subscriptions/create", to: "subscriptions#create", via: :post
      match "addresses/new",        to: "addresses#new",    via: :post
      match "addresses/create",     to: "addresses#create", via: :post
      match "*path",                to: "api#options",          via: :options
    end
  end

  resource :onboarding, only: [:update], controller: "onboarding"

  namespace :onboarding do
    resources :imports, only: [:show, :create]
    resource :subscriptions, only: [:update]
  end

  constraints lambda { |request| AuthConstraint.admin?(request) } do
    namespace :admin do
      resources :users, only: [:index, :show, :destroy] do
        member do
          post :reset_password
        end
      end
      resources :deleted_users, only: [:show]
      resource :app_store_order, only: [:show]
      resources :feeds, only: [:index]
    end
  end

  namespace :app_store do
    resources :notifications_v2, only: :create
  end

end
