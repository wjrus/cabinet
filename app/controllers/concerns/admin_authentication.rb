module AdminAuthentication
  extend ActiveSupport::Concern

  included do
    helper_method :current_admin
  end

  private

  def current_admin
    return @current_admin if defined?(@current_admin)

    @current_admin = authenticated_admin
  end

  def authenticated_admin
    return unless session[:admin_id] && session[:signed_in_at].to_i > 7.days.ago.to_i

    admin = CatalogAccount.find_by(id: session[:admin_id])
    return unless admin

    key = admin_session_key(admin, session[:admin_authentication])
    admin if key && ActiveSupport::SecurityUtils.secure_compare(key, session[:admin_session_key].to_s)
  end

  def require_admin
    redirect_to new_session_path unless current_admin
  end

  def start_admin_session(admin, authentication: "password")
    reset_session
    session[:admin_id] = admin.id
    session[:admin_authentication] = authentication
    session[:admin_session_key] = admin_session_key(admin, authentication)
    session[:signed_in_at] = Time.current.to_i
  end

  def admin_session_key(admin, authentication)
    if GoogleSignIn.configured?
      return unless authentication == "google" && admin.google_subject.present? && GoogleSignIn.allowed_email?(admin.email)

      Digest::SHA256.hexdigest("google:#{admin.google_subject}")
    elsif GoogleSignIn.password_enabled? && (authentication.nil? || authentication == "password")
      admin.session_key
    end
  end
end
