class AccountsController < ApplicationController
  before_action :no_store, :require_account, :set_account

  def show
  end

  def update
    theme = params.expect(catalog_account: [ :theme ])[:theme]
    if CatalogAccount::THEMES.include?(theme) && @account.update(theme: theme)
      redirect_to account_path, status: :see_other, notice: "Preferences saved."
    else
      @account.errors.add(:theme, "must be System, Light, or Dark") if @account.errors.empty?
      render :show, formats: [ :html ], status: :unprocessable_content
    end
  end

  private

  def set_account
    @account = current_account
  end
end
