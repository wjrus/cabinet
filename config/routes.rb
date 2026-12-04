Rails.application.routes.draw do
  root "collections#index"
  resource :session, only: %i[new create destroy]
  resource :account, only: %i[show update]
  resource :theme_preference, only: :update
  resource :collection_preference, only: :update
  get "auth/google_oauth2/callback" => "sessions#google", as: :google_oauth_callback
  get "auth/failure" => "sessions#google_failure"
  resources :collections, only: :show, param: :slug do
    resources :items, only: :show
  end
  get "covers/:id/:size(/:side)" => "covers#show", as: :cover_asset,
    constraints: { size: /thumb|detail/, side: /back/ }

  get "audio/:id" => "audio_files#show", as: :audio_playback

  namespace :admin do
    root "dashboard#show"
  end

  scope :my, as: :my, module: :catalog do
    resource :music_lookup, only: :create
    resources :collections do
      resource :discogs_import, only: %i[new create]
      resource :csv_export, only: %i[new show], controller: "collection_exports"
      resource :sleeve_scan, only: %i[show create update] do
        get :items
      end
      resources :items, except: %i[index show] do
        resource :discogs_cover, only: :show do
          get :image
        end
        resources :audio_files, only: %i[show create update destroy] do
          get :download, on: :member
        end
      end
    end
  end

  get "up" => "rails/health#show", as: :rails_health_check
end
