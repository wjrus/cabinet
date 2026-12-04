class SessionsController < ApplicationController
  before_action :no_store
  rate_limit to: 10, within: 5.minutes, only: :create, with: -> {
    flash.now[:alert] = "Too many sign-in attempts. Try again in a few minutes."
    render :new, status: :too_many_requests
  }

  def new
    redirect_to my_collections_path if current_account
  end

  def create
    return redirect_to new_session_path, status: :see_other unless GoogleSignIn.password_enabled?

    if (account = CatalogAccount.authenticate_by(email: params[:email].to_s.first(254), password: params[:password].to_s))
      start_account_session(account, authentication: "password")
      redirect_to my_collections_path, status: :see_other
    else
      flash.now[:alert] = "Email or password is incorrect."
      render :new, status: :unprocessable_entity
    end
  end

  def google
    if (account = GoogleSignIn.authenticate(request.env["omniauth.auth"]))
      start_account_session(account, authentication: "google")
      redirect_to my_collections_path, status: :see_other
    else
      redirect_to new_session_path, alert: "Cabinet could not verify this Google account. Try another account or sign in again.", status: :see_other
    end
  end

  def google_failure
    redirect_to new_session_path, alert: "Google sign-in could not be completed. Please try again.", status: :see_other
  end

  def destroy
    reset_session
    redirect_to root_path, status: :see_other
  end
end
