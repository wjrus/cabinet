module AccountAuthentication
  extend ActiveSupport::Concern

  included do
    helper_method :current_account, :current_admin, :discogs_cover_proxy_enabled?
  end

  private

  def current_account
    return @current_account if defined?(@current_account)

    @current_account = authenticated_account
  end

  def current_admin
    account = current_account
    return unless account
    return account if session[:account_authentication] == "password"

    account if account.google_managed_email? && GoogleSignIn.allowed_email?(account.email)
  end

  def discogs_cover_proxy_enabled?
    current_admin && (GoogleSignIn.password_enabled? || GoogleSignIn.admin_emails.one?)
  end

  def authenticated_account
    return unless session[:account_id] && session[:signed_in_at].to_i > 7.days.ago.to_i

    account = CatalogAccount.find_by(id: session[:account_id])
    return unless account

    key = account_session_key(account, session[:account_authentication])
    account if key && ActiveSupport::SecurityUtils.secure_compare(key, session[:account_session_key].to_s)
  end

  def require_account
    redirect_to new_session_path, status: :see_other unless current_account
  end

  def require_admin
    return if current_admin

    redirect_to current_account ? my_collections_path : new_session_path, status: :see_other
  end

  def start_account_session(account, authentication:)
    reset_session
    session[:account_id] = account.id
    session[:account_authentication] = authentication
    session[:account_session_key] = account_session_key(account, authentication)
    session[:signed_in_at] = Time.current.to_i
  end

  def account_session_key(account, authentication)
    case authentication
    when "google"
      Digest::SHA256.hexdigest("google:#{account.google_subject}") if GoogleSignIn.configured? && account.google_subject.present?
    when "password"
      account.session_key if GoogleSignIn.password_enabled?
    end
  end
end
