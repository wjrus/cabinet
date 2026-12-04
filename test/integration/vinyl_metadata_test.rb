require "test_helper"
require "csv"

class VinylMetadataTest < ActionDispatch::IntegrationTest
  RELEASE_ID = "11111111-2222-4333-8444-555555555555"
  PASSWORD = "example vinyl metadata password"

  test "keeps a MusicBrainz release reference independent of artwork and exports the standard metadata" do
    owner = CatalogAccount.create!(email: "vinyl-metadata@example.org", password: PASSWORD)
    collection = owner.collections.create!(name: "Example record collection", preset: :vinyl, visibility: :public)
    post session_path, params: { email: owner.email, password: PASSWORD }
    assert_redirected_to my_collections_path

    post my_collection_items_path(collection), params: { item: {
      title: "Example pressing", year: 1997, musicbrainz_release_id: " #{RELEASE_ID.upcase} ",
      field_values: { release_date: "1997-05", playback_speed: "45 RPM", edition: "Example reissue" }
    } }
    item = collection.items.sole
    assert_redirected_to edit_my_collection_item_path(collection, item)
    assert_equal RELEASE_ID, item.musicbrainz_release_id
    assert_nil item.cover_art_mbid

    patch my_collection_item_path(collection, item), params: { item: { musicbrainz_release_id: "not-a-release" } }
    assert_response :unprocessable_content
    assert_equal RELEASE_ID, item.reload.musicbrainz_release_id

    get my_collection_csv_export_path(collection, format: :csv)
    assert_response :success
    row = CSV.parse(response.body, headers: true).sole
    assert_equal [ RELEASE_ID, "1997-05", "45 RPM", "Example reissue" ],
      row.values_at("MusicBrainz release ID", "Release date", "Playback speed", "Edition")

    delete session_path
    get collection_item_path(collection.slug, item)
    assert_response :success
    assert_select "a[href=?]", "https://musicbrainz.org/release/#{RELEASE_ID}", text: "View MusicBrainz release"
    assert_select "dd", text: "1997-05"
  end
end
