require "test_helper"

class AccountPreferencesTest < ActionDispatch::IntegrationTest
  PASSWORD = "synthetic account password".freeze
  AVATAR_URL = "https://lh3.googleusercontent.com/a/synthetic-cabinet-avatar".freeze

  test "guests follow the system theme and cannot access account preferences" do
    get root_path
    assert_response :success
    assert_select 'html[data-theme="system"]'
    assert_equal "(prefers-color-scheme: dark)", dark_stylesheet["media"]
    assert_select "nav a[href=?]", new_session_path, text: "Sign in"
    assert_select "nav a[href=?]", account_path, count: 0
    assert_select "nav a[href=?]", my_collections_path, count: 0

    get account_path
    assert_redirected_to new_session_path
    assert_includes response.headers.fetch("Cache-Control"), "no-store"
    patch account_path, params: { catalog_account: { theme: "dark" } }
    assert_redirected_to new_session_path
  end

  test "an account can change its theme but not its Google display name or email" do
    account = CatalogAccount.create!(email: "account-admin@example.org", display_name: "Sample Operator", password: PASSWORD)
    sign_in(account)
    get account_path
    assert_response :success
    assert_includes response.headers.fetch("Cache-Control"), "no-store"
    assert_select "nav a[href=?]", admin_root_path, text: "Admin"
    assert_select 'input[name="catalog_account[theme]"][value="system"][checked]'
    assert_select "form[action=?]", session_path
    assert_select 'nav [aria-label="Account"] .account-avatar', text: "S"

    patch account_path, params: { catalog_account: { theme: "dark", display_name: "Changed", email: "different@example.org" } }
    assert_redirected_to account_path
    assert_includes response.headers.fetch("Cache-Control"), "no-store"
    assert_equal "dark", account.reload.theme
    assert_equal "Sample Operator", account.display_name
    assert_equal "account-admin@example.org", account.email
    follow_redirect!
    assert_select 'html[data-theme="dark"]'
    assert_equal "all", dark_stylesheet["media"]
    get root_path
    assert_select 'html[data-theme="dark"]'

    patch account_path, params: { catalog_account: { theme: "invalid" } }
    assert_response :unprocessable_content
    assert_equal "dark", account.reload.theme
    assert_select 'html[data-theme="dark"]'
    assert_select "[role=alert]", text: /Theme must be System, Light, or Dark/

    patch account_path, params: { catalog_account: { theme: "light" } }
    assert_redirected_to account_path
    follow_redirect!
    assert_select 'html[data-theme="light"]'
    assert_nil dark_stylesheet
    delete session_path
    assert_redirected_to root_path
    follow_redirect!
    assert_select 'html[data-theme="system"]'
  end

  test "ordinary Google accounts have their own navigation and private profile details" do
    settings = {
      "GOOGLE_CLIENT_ID" => "account-test-client", "GOOGLE_CLIENT_SECRET" => "account-test-placeholder",
      "CABINET_ADMIN_EMAILS" => "different-admin@example.org"
    }
    previous_env = settings.keys.index_with { |key| ENV[key] }
    previous_mode = OmniAuth.config.test_mode
    previous_auth = OmniAuth.config.mock_auth[:google_oauth2]
    ENV.update(settings)
    OmniAuth.config.test_mode = true
    subject = "101000000000000000001"
    OmniAuth.config.mock_auth[:google_oauth2] = OmniAuth::AuthHash.new(
      provider: "google_oauth2", uid: subject,
      extra: { raw_info: { sub: subject, email: "sample-listener@example.org", email_verified: true,
        name: "Sample Listener", picture: AVATAR_URL } }
    )

    get google_oauth_callback_path
    assert_redirected_to my_collections_path
    get root_path
    assert_response :success
    assert_select "nav a[href=?]", my_collections_path, text: "My collections"
    assert_select "nav a[href=?]", admin_root_path, count: 0
    assert_select 'nav [aria-label="Account"] img[src=?][referrerpolicy="no-referrer"]', AVATAR_URL
    assert_not_includes response.body, "sample-listener@example.org"

    get account_path
    assert_response :success
    assert_select "h2", text: "Sample Listener"
    assert_select ".account-identity p", text: "sample-listener@example.org"
  ensure
    ENV.update(previous_env)
    OmniAuth.config.test_mode = previous_mode
    OmniAuth.config.mock_auth[:google_oauth2] = previous_auth
  end

  private

  def sign_in(account)
    post session_path, params: { email: account.email, password: PASSWORD }
    assert_redirected_to my_collections_path
  end

  def dark_stylesheet
    css_select('link[rel="stylesheet"]').find { |link| link["href"].include?("theme_dark") }
  end
end
