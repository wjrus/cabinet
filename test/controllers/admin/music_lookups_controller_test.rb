require "test_helper"

class Admin::MusicLookupsControllerTest < ActionDispatch::IntegrationTest
  test "requires an admin session even for barcode lookup" do
    post admin_music_lookup_path, params: { music_lookup: { barcode: "042526000010" } }, as: :json

    assert_redirected_to new_session_path
    assert_equal "no-store", response.headers["Cache-Control"]
  end

  test "rejects an invalid release selection before requesting a tracklist" do
    admin = CatalogAccount.create!(email: "metadata@example.org", password: "example-test-password")
    post session_path, params: { email: admin.email, password: "example-test-password" }
    assert_response :see_other

    post admin_music_lookup_path, params: { music_lookup: { release_id: "../work" } }, as: :json

    assert_response :unprocessable_content
    assert_equal "Choose a MusicBrainz release first.", response.parsed_body["error"]
    assert_equal "no-store", response.headers["Cache-Control"]
  end
end
