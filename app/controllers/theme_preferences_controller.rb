class ThemePreferencesController < ApplicationController
  before_action :no_store

  def update
    theme = params.expect(:theme)
    return head :unprocessable_content unless CatalogAccount::THEMES.include?(theme)

    unless current_account
      if theme == "system"
        cookies.delete(:cabinet_theme)
      else
        cookies[:cabinet_theme] = { value: theme, expires: 1.year.from_now, httponly: true, secure: request.ssl?, same_site: :lax }
      end
    end

    redirect_back_or_to root_path, allow_other_host: false, status: :see_other
  end
end
