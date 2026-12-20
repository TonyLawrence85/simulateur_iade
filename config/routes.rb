Rails.application.routes.draw do
  devise_for :users

  authenticated :user do
    root "simulations#index", as: :authenticated_root
  end

  unauthenticated do
    root "pages#home"
  end

  get "mentions-legales", to: "pages#mentions_legales", as: :mentions_legales
  get "politique-de-confidentialite", to: "pages#politique_confidentialite", as: :politique_confidentialite

  get "manifest.json",  to: "rails/pwa#manifest",       as: :pwa_manifest
  get "service-worker", to: "rails/pwa#service_worker", as: :pwa_service_worker

  resources :simulations, param: :token, only: [:index, :new, :create, :show] do
    member do
      get  :compare
      post :compare
      post :upload_bulletin
      post :estimer_impot
    end
    collection do
      get  :tib_preview
      post :extract_bulletin
      post :preview
    end
  end

  namespace :admin do
    resources :simulations, only: %i[index show]
    resources :users, only: %i[index] do
      member do
        patch :toggle_admin
      end
    end
  end

  get  "carrieres/promotion-2e-grade", to: "carrieres#new_promotion",         as: :new_carriere_promotion
  get  "carrieres/ide-vers-iade",      to: "carrieres#new_reclassement_ide",  as: :new_carriere_reclassement_ide
  get  "carrieres/as-vers-ide",        to: "carrieres#new_reclassement_as",   as: :new_carriere_reclassement_as
  post "carrieres",                    to: "carrieres#create"
  resources :carrieres, param: :token, only: %i[index show]
end
