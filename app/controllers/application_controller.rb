class ApplicationController < ActionController::Base
  include AccountAuthentication

  allow_browser versions: :modern
  stale_when_importmap_changes

  helper_method :current_theme

  private

  def current_theme
    current_account&.theme || cookies[:cabinet_theme].presence_in(CatalogAccount::THEMES) || "system"
  end

  def vary_catalog_by_browser
    response.headers["Vary"] = "Cookie"
    no_store if current_account || current_theme != "system"
  end
end
