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
    assert_select ".account-menu", count: 0
    assert_select 'form.guest-theme-switch[action=?][method="post"][data-turbo="false"]', theme_preference_path do
      assert_select 'input[name="_method"][value="patch"]'
      assert_select '[role="group"][aria-label="Theme"].segmented-control' do
        assert_select 'button[name="theme"]', count: 3
        assert_select 'button[value="system"][aria-pressed="true"]', text: "System"
        assert_select 'button[value="light"][aria-pressed="false"]', text: "Light"
        assert_select 'button[value="dark"][aria-pressed="false"]', text: "Dark"
      end
    end
    assert_includes response.headers.fetch("Vary"), "Cookie"

    get account_path
    assert_redirected_to new_session_path
    assert_includes response.headers.fetch("Cache-Control"), "no-store"
    patch account_path, params: { catalog_account: { theme: "dark" } }
    assert_redirected_to new_session_path
  end

  test "guest theme follows the browser across public pages and is separate from the account" do
    account = CatalogAccount.create!(email: "browser-theme@example.org", password: PASSWORD, theme: "light")
    collection = account.collections.create!(name: "Synthetic shelf", preset: :vinyl, visibility: :public)
    item = collection.items.create!(title: "Synthetic pressing")

    https!
    previous_url = collection_url(collection.slug, view: "list")
    patch theme_preference_path, params: { theme: "dark" }, headers: { "Referer" => previous_url }
    assert_redirected_to collection_url(collection.slug, view: "list")
    assert_equal "dark", cookies[:cabinet_theme]
    assert_match(/secure; httponly; samesite=lax/i, response.headers.fetch("Set-Cookie"))
    follow_redirect!
    assert_select 'html[data-theme="dark"]'
    assert_select '.guest-theme-switch button[value="dark"][aria-pressed="true"]'
    assert_equal "all", dark_stylesheet["media"]
    assert_includes response.headers.fetch("Cache-Control"), "no-store"
    assert_includes response.headers.fetch("Vary"), "Cookie"
    get collection_item_path(collection.slug, item)
    assert_select 'html[data-theme="dark"]'
    assert_includes response.headers.fetch("Vary"), "Cookie"

    sign_in(account)
    get root_path
    assert_select 'html[data-theme="light"]'
    assert_select '.account-menu button[value="light"][aria-pressed="true"]'
    assert_select ".guest-theme-switch", count: 0
    patch theme_preference_path, params: { theme: "light" }
    assert_equal "dark", cookies[:cabinet_theme]
    delete session_path
    follow_redirect!
    assert_select 'html[data-theme="dark"]'

    patch theme_preference_path, params: { theme: "unknown" }
    assert_response :unprocessable_content
    assert_equal "dark", cookies[:cabinet_theme]

    patch theme_preference_path, params: { theme: "light" }, headers: { "Referer" => "https://example.org/leave" }
    assert_redirected_to root_path
    follow_redirect!
    assert_select 'html[data-theme="light"]'
    assert_nil dark_stylesheet

    patch theme_preference_path, params: { theme: "system" }
    follow_redirect!
    assert_select 'html[data-theme="system"]'
    assert_empty cookies[:cabinet_theme].to_s
    assert_equal "(prefers-color-scheme: dark)", dark_stylesheet["media"]
  end

  test "the account menu saves the theme and returns to the same page" do
    account = CatalogAccount.create!(email: "account-admin@example.org", display_name: "Sample Operator", password: PASSWORD)
    sign_in(account)
    get my_collections_path, params: { page: 2 }
    assert_response :success
    assert_select "nav a[href=?]", admin_root_path, text: "Admin"
    assert_select 'nav summary[aria-label="Account"] .account-avatar', text: "S"
    assert_select ".account-menu a[href=?]", account_path, text: "Account settings"
    assert_select ".account-menu form[action=?] button", session_path, text: "Sign out"
    assert_select '.account-menu form[action=?][data-turbo="false"]', account_path do
      assert_select 'input[name="_method"][value="patch"]'
      assert_select 'button[name="catalog_account[theme]"]', count: 3
      assert_select 'button[value="system"][aria-pressed="true"]', text: "System"
      assert_select 'button[value="light"][aria-pressed="false"]', text: "Light"
      assert_select 'button[value="dark"][aria-pressed="false"]', text: "Dark"
    end

    get account_path
    assert_response :success
    assert_includes response.headers.fetch("Cache-Control"), "no-store"
    assert_select 'main button[name="catalog_account[theme]"]', count: 0

    previous_url = my_collections_url(page: 2)
    patch account_path,
      params: { catalog_account: { theme: "dark", display_name: "Changed", email: "different@example.org" } },
      headers: { "Referer" => previous_url }
    assert_response :see_other
    assert_redirected_to previous_url
    assert_includes response.headers.fetch("Cache-Control"), "no-store"
    assert_equal "dark", account.reload.theme
    assert_equal "Sample Operator", account.display_name
    assert_equal "account-admin@example.org", account.email
    follow_redirect!
    assert_select 'html[data-theme="dark"]'
    assert_equal "all", dark_stylesheet["media"]
    assert_select '.account-menu button[value="dark"][aria-pressed="true"]'
    get root_path
    assert_select 'html[data-theme="dark"]'

    patch account_path, params: { catalog_account: { theme: "invalid" } }
    assert_response :unprocessable_content
    assert_equal "dark", account.reload.theme
    assert_select 'html[data-theme="dark"]'
    assert_select "[role=alert]", text: /Theme must be System, Light, or Dark/

    patch account_path, params: { catalog_account: { theme: "light" } },
      headers: { "Referer" => "https://example.org/leave" }
    assert_redirected_to account_path
    follow_redirect!
    assert_select 'html[data-theme="light"]'
    assert_nil dark_stylesheet

    patch account_path, params: { catalog_account: { theme: "system" } }
    assert_redirected_to account_path
    follow_redirect!
    assert_select 'html[data-theme="system"]'
    assert_equal "(prefers-color-scheme: dark)", dark_stylesheet["media"]
    assert_equal "system", account.reload.theme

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
    assert_select 'nav summary[aria-label="Account"] img[src=?][referrerpolicy="no-referrer"]', AVATAR_URL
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
