require "test_helper"

class GoogleSignInTest < ActionDispatch::IntegrationTest
  ADMIN_EMAIL = "operator@example.org"
  MEMBER_EMAIL = "listener@example.net"
  SUBJECT = "100000000000000000001"
  PASSWORD = "example sign-in password"
  GOOGLE_PATH = "/auth/google_oauth2"
  AVATAR_URL = "https://lh3.googleusercontent.com/a/synthetic-profile"
  SETTINGS = {
    "GOOGLE_CLIENT_ID" => "local-test-client",
    "GOOGLE_CLIENT_SECRET" => "local-test-placeholder",
    "CABINET_ADMIN_EMAILS" => "someone@example.net, OPERATOR@example.org"
  }.freeze

  setup do
    @previous_settings = SETTINGS.keys.index_with { |key| ENV[key] }
    @previous_test_mode = OmniAuth.config.test_mode
    @previous_mock_auth = OmniAuth.config.mock_auth[:google_oauth2]
    ENV.update(SETTINGS)
    OmniAuth.config.test_mode = true
  end

  teardown do
    ENV.update(@previous_settings)
    OmniAuth.config.test_mode = @previous_test_mode
    OmniAuth.config.mock_auth[:google_oauth2] = @previous_mock_auth
  end

  test "a verified allowlisted Workspace account signs in and pins the provider subject" do
    assert_difference("CatalogAccount.count", 1) do
      google_callback(email: "Operator@example.org")
    end

    assert_redirected_to my_collections_path
    account = CatalogAccount.find_by!(email: ADMIN_EMAIL)
    assert_equal SUBJECT, account.google_subject
    assert account.google_managed_email?
    get admin_root_path
    assert_response :success
  end

  test "a verified allowlisted Workspace account can link an existing password admin" do
    account = CatalogAccount.create!(email: ADMIN_EMAIL, password: PASSWORD)

    assert_no_difference("CatalogAccount.count") do
      google_callback
    end

    assert_redirected_to my_collections_path
    assert_equal SUBJECT, account.reload.google_subject
  end

  test "a verified ordinary Google account signs in without site administration" do
    assert_difference("CatalogAccount.count", 1) do
      google_callback(email: MEMBER_EMAIL, hosted_domain: nil, name: "  Sample   Listener  ", picture: AVATAR_URL)
    end

    assert_redirected_to my_collections_path
    account = CatalogAccount.find_by!(google_subject: SUBJECT)
    assert_equal MEMBER_EMAIL, account.email
    assert_equal "Sample Listener", account.display_name
    assert_equal AVATAR_URL, account.google_avatar_url
    assert_equal "system", account.theme
    assert_not account.google_managed_email?
    assert_member_session
  end

  test "unverified allowlisted accounts cannot sign in or create an admin" do
    assert_no_difference("CatalogAccount.count") do
      google_callback(verified: false)
    end

    assert_denied
  end

  test "an external email cannot link an existing password operator" do
    account = CatalogAccount.create!(email: ADMIN_EMAIL, password: PASSWORD)

    assert_no_difference("CatalogAccount.count") do
      google_callback(hosted_domain: nil)
    end

    assert_denied
    assert_nil account.reload.google_subject
  end

  test "an allowlisted external email can join without site administration" do
    google_callback(hosted_domain: nil)

    assert_redirected_to my_collections_path
    assert_not CatalogAccount.find_by!(google_subject: SUBJECT).google_managed_email?
    assert_member_session
  end

  test "an allowlisted email cannot sign in with a different subject after linking" do
    google_callback
    assert_redirected_to my_collections_path
    delete session_path

    assert_no_difference("CatalogAccount.count") do
      google_callback(uid: "100000000000000000002")
    end

    assert_denied
    assert_equal SUBJECT, CatalogAccount.find_by!(email: ADMIN_EMAIL).google_subject
  end

  test "a mismatched userinfo subject cannot create a member" do
    assert_no_difference("CatalogAccount.count") do
      google_callback(email: MEMBER_EMAIL, claim_subject: "100000000000000000002")
    end

    assert_denied
  end

  test "returning members are matched by their subject when their profile changes" do
    google_callback(email: MEMBER_EMAIL, name: "Sample listener", picture: AVATAR_URL)
    account = CatalogAccount.find_by!(google_subject: SUBJECT)
    account.update!(theme: "dark")
    delete session_path

    assert_no_difference("CatalogAccount.count") do
      google_callback(email: "updated@example.net", name: "Updated listener", picture: "https://lh3.googleusercontent.com.example.org/a/fake")
    end

    assert_redirected_to my_collections_path
    assert_equal "updated@example.net", account.reload.email
    assert_equal "Updated listener", account.display_name
    assert_equal "dark", account.theme
    assert_nil account.google_avatar_url
  end

  test "a previously managed account with an unmanaged email loses administration" do
    google_callback
    assert_redirected_to my_collections_path
    get admin_root_path
    assert_response :success

    google_callback(hosted_domain: nil)
    assert_redirected_to my_collections_path
    assert_member_session
  end

  test "removing an allowlisted Google admin leaves their member session active" do
    google_callback
    assert_redirected_to my_collections_path
    get admin_root_path
    assert_response :success

    ENV["CABINET_ADMIN_EMAILS"] = "someone@example.net"
    assert_member_session
  end

  test "password sign-in works only while Google credentials are unconfigured" do
    account = CatalogAccount.create!(email: ADMIN_EMAIL, password: PASSWORD)
    get new_session_path
    assert_select "form[action=?][method=post]", GOOGLE_PATH
    assert_select 'input[type="password"]', count: 0

    post session_path, params: { email: account.email, password: PASSWORD }
    get admin_root_path
    assert_redirected_to new_session_path

    ENV.delete("GOOGLE_CLIENT_ID")
    ENV.delete("GOOGLE_CLIENT_SECRET")
    get new_session_path
    assert_select 'input[type="password"]'
    assert_select "form[action=?]", GOOGLE_PATH, count: 0

    post session_path, params: { email: account.email, password: PASSWORD }
    assert_redirected_to my_collections_path
    get admin_root_path
    assert_response :success
  end

  test "Google initiation requires POST" do
    get GOOGLE_PATH
    assert_response :not_found
  end

  test "incomplete Google configuration cannot enable password sign-in" do
    account = CatalogAccount.create!(email: ADMIN_EMAIL, password: PASSWORD)
    ENV.delete("GOOGLE_CLIENT_SECRET")
    get new_session_path
    assert_select 'input[type="password"]', count: 0

    post session_path, params: { email: account.email, password: PASSWORD }
    get admin_root_path
    assert_redirected_to new_session_path
  end

  test "Google initiation verifies the Rails form authenticity token" do
    protection = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true

    post GOOGLE_PATH
    assert_response :redirect
    assert_equal "/auth/failure", URI.parse(response.location).path

    get new_session_path
    token = css_select("form[action='#{GOOGLE_PATH}'] input[name=authenticity_token]").sole["value"]
    post GOOGLE_PATH, params: { authenticity_token: token }
    assert_redirected_to google_oauth_callback_path
  ensure
    ActionController::Base.allow_forgery_protection = protection
  end

  test "real Google callback rejects missing OAuth state before processing a provider error" do
    OmniAuth.config.test_mode = false
    get google_oauth_callback_path, params: { error: "access_denied" }

    assert_response :redirect
    failure = URI.parse(response.location)
    assert_equal "/auth/failure", failure.path
    assert_equal "csrf_detected", URI.decode_www_form(failure.query).to_h["message"]
    follow_redirect!
    assert_redirected_to new_session_path
    get admin_root_path
    assert_redirected_to new_session_path
  end

  private
    def google_callback(email: ADMIN_EMAIL, uid: SUBJECT, verified: true, hosted_domain: "example.org", claim_subject: uid, name: nil, picture: nil)
      claims = { email: email, email_verified: verified, sub: claim_subject, hd: hosted_domain, name: name, picture: picture }.compact
      OmniAuth.config.mock_auth[:google_oauth2] = OmniAuth::AuthHash.new(
        provider: "google_oauth2",
        uid: uid,
        info: { email: email },
        extra: { raw_info: claims }
      )
      get google_oauth_callback_path
    end

    def assert_denied
      assert_redirected_to new_session_path
      get admin_root_path
      assert_redirected_to new_session_path
    end

    def assert_member_session
      get admin_root_path
      assert_redirected_to my_collections_path
      get my_collections_path
      assert_response :success
      get new_session_path
      assert_redirected_to my_collections_path
    end
end
