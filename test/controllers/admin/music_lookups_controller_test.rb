require "test_helper"

class Admin::MusicLookupsControllerTest < ActionDispatch::IntegrationTest
  test "requires a session even for barcode lookup" do
    post my_music_lookup_path, params: { music_lookup: { barcode: "042526000010" } }, as: :json

    assert_redirected_to new_session_path
    assert_equal "no-store", response.headers["Cache-Control"]
  end

  test "rejects an invalid release selection before requesting a tracklist" do
    admin = CatalogAccount.create!(email: "metadata@example.org", password: "example-test-password")
    post session_path, params: { email: admin.email, password: "example-test-password" }
    assert_response :see_other

    post my_music_lookup_path, params: { music_lookup: { release_id: "../work" } }, as: :json

    assert_response :unprocessable_content
    assert_equal "Choose a MusicBrainz release first.", response.parsed_body["error"]
    assert_equal "no-store", response.headers["Cache-Control"]
  end

  test "Discogs has its own configuration and leaves MusicBrainz release IDs separate" do
    token = ENV["DISCOGS_TOKEN"]
    ENV["DISCOGS_TOKEN"] = "your_discogs_token_here"
    sign_in_for_cover

    post my_music_lookup_path, params: { music_lookup: { provider: "discogs", creator: "Sample Artist", title: "Sample Release" } }, as: :json

    assert_response :service_unavailable
    assert_match(/Discogs.*personal access token/, response.parsed_body["error"])
    assert_equal "no-store", response.headers["Cache-Control"]

    post my_music_lookup_path, params: { music_lookup: { artwork_discogs_id: "../art" } }, as: :json

    assert_response :success
    assert_equal({ "cover_art_mbid" => nil, "cover_art_url" => nil }, response.parsed_body)
  ensure
    ENV["DISCOGS_TOKEN"] = token
  end

  test "rejects an unreadable multipart cover instead of treating it as a text search" do
    contact = ENV["MUSICBRAINZ_CONTACT"]
    owner = sign_in_for_cover
    ENV["MUSICBRAINZ_CONTACT"] = "metadata@example.org"
    collection = owner.collections.create!(name: "Sample discs", preset: :compact_disc)
    file = Rack::Test::UploadedFile.new(StringIO.new(+"synthetic invalid image"), "image/jpeg", original_filename: "cover-photo")

    post my_music_lookup_path, params: { music_lookup: { cover: file, collection_id: collection.id } }, headers: { "Accept" => "application/json" }

    assert_response :unprocessable_content
    assert_equal "The cover photo must be a JPEG, PNG or WebP image.", response.parsed_body["error"]
    assert_equal "no-store", response.headers["Cache-Control"]
  ensure
    ENV["MUSICBRAINZ_CONTACT"] = contact
  end

  test "searches fail before requesting a provider if the format conflicts with the collection" do
    owner = sign_in_for_cover
    records = owner.collections.create!(name: "Sample records", preset: :vinyl)
    discs = owner.collections.create!(name: "Sample discs", preset: :compact_disc)

    post my_music_lookup_path, params: { music_lookup: {
      provider: "discogs", collection_id: records.id, title: "Sample release", format: "CD"
    } }, as: :json

    assert_response :unprocessable_content
    assert_equal "Choose a physical format for this collection.", response.parsed_body["error"]

    post my_music_lookup_path, params: { music_lookup: { collection_id: discs.id, barcode: "042526000010", format: "7″ Vinyl" } }, as: :json

    assert_response :unprocessable_content
    assert_equal "Choose a physical format for this collection.", response.parsed_body["error"]
  end

  test "exact Discogs details validate the owned vinyl collection and release ID" do
    owner = sign_in_for_cover
    records = owner.collections.create!(name: "Sample records", preset: :vinyl)
    discs = owner.collections.create!(name: "Sample discs", preset: :compact_disc)

    post my_music_lookup_path, params: { music_lookup: {
      provider: "discogs", collection_id: discs.id, discogs_release_id: "123456"
    } }, as: :json
    assert_response :unprocessable_content
    assert_equal "Choose a Vinyl collection for pressing details.", response.parsed_body["error"]

    post my_music_lookup_path, params: { music_lookup: {
      provider: "discogs", collection_id: records.id, discogs_release_id: "../release"
    } }, as: :json
    assert_response :unprocessable_content
    assert_equal "Choose a valid Discogs release ID.", response.parsed_body["error"]
    assert_equal "no-store", response.headers["Cache-Control"]
  end

  private
    def sign_in_for_cover
      admin = CatalogAccount.create!(email: "cover-test@example.org", password: "example-cover-password")
      post session_path, params: { email: admin.email, password: "example-cover-password" }
      assert_response :see_other
      admin
    end
end
