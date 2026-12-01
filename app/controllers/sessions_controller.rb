class SessionsController < ApplicationController
  before_action :no_store
  rate_limit to: 10, within: 5.minutes, only: :create, with: -> {
    flash.now[:alert] = "Too many sign-in attempts. Try again in a few minutes."
    render :new, status: :too_many_requests
  }

  def new
    redirect_to admin_root_path if current_admin
  end

  def create
    if (admin = CatalogAccount.authenticate_by(email: params[:email].to_s.first(254), password: params[:password].to_s))
      start_admin_session(admin)
      redirect_to admin_root_path, status: :see_other
    else
      flash.now[:alert] = "Email or password is incorrect."
      render :new, status: :unprocessable_entity
    end
  end

  def destroy
    reset_session
    redirect_to root_path, status: :see_other
  end
end
