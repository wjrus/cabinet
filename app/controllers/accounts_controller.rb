class AccountsController < ApplicationController
  before_action :no_store, :require_account, :set_account

  def show
  end

  def update
    theme = params.expect(catalog_account: [ :theme ])[:theme]
    if CatalogAccount::THEMES.include?(theme) && @account.update(theme: theme)
      redirect_back_or_to account_path, allow_other_host: false, status: :see_other
    else
      @account.errors.add(:theme, "must be System, Light, or Dark") if @account.errors.empty?
      flash.now[:alert] = @account.errors.full_messages.to_sentence
      render :show, formats: [ :html ], status: :unprocessable_content
    end
  end

  private

  def set_account
    @account = current_account
  end
end
