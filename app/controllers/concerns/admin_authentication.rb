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
    admin if admin && ActiveSupport::SecurityUtils.secure_compare(admin.session_key, session[:admin_session_key].to_s)
  end

  def require_admin
    redirect_to new_session_path unless current_admin
  end

  def start_admin_session(admin)
    reset_session
    session[:admin_id] = admin.id
    session[:admin_session_key] = admin.session_key
    session[:signed_in_at] = Time.current.to_i
  end
end
