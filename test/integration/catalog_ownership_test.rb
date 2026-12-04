require "test_helper"

class CatalogOwnershipTest < ActionDispatch::IntegrationTest
  PASSWORD = "example catalog password".freeze

  setup do
    owner = CatalogAccount.create!(email: "catalog-owner@example.org", password: PASSWORD)
    @records = owner.collections.create!(name: "Owner's records", preset: :vinyl)
    @record = @records.items.create!(title: "Owner's pressing")
    @account = CatalogAccount.create!(email: "another-cataloger@example.org", password: PASSWORD)

    post session_path, params: { email: @account.email, password: PASSWORD }
    assert_redirected_to my_collections_path
  end

  test "a collection is created for the signed-in account" do
    post my_collections_path, params: { collection: { name: "New shelf", preset: "books", owner_id: @records.owner_id } }

    collection = @account.collections.find_by!(name: "New shelf")
    assert_redirected_to my_collection_path(collection)
    assert_equal "books", collection.preset
  end

  test "another account cannot modify items or upload audio" do
    assert_no_difference "Item.count" do
      post my_collection_items_path(@records), params: { item: { title: "New pressing" } }
      assert_response :not_found
    end

    patch my_collection_item_path(@records, @record), params: { item: { title: "Changed pressing" } }
    assert_response :not_found
    assert_equal "Owner's pressing", @record.reload.title

    assert_no_difference "AudioFile.count" do
      post my_collection_item_audio_files_path(@records, @record), params: { audio_file: { label: "New audio" } }
      assert_response :not_found
    end
  end

  test "another account cannot import or export a collection" do
    post my_collection_discogs_import_path(@records)
    assert_response :not_found

    get my_collection_csv_export_path(@records, format: :csv), params: { include_private_notes: "1" }
    assert_response :not_found
  end

  test "metadata lookup rejects another account's collection or saved cover" do
    own_records = @account.collections.create!(name: "My records", preset: :vinyl)

    post my_music_lookup_path, params: { music_lookup: { collection_id: @records.id, title: @record.title } }, as: :json
    assert_response :not_found

    post my_music_lookup_path, params: { music_lookup: { collection_id: own_records.id, item_id: @record.id } }, as: :json
    assert_response :not_found

    post my_music_lookup_path, params: { music_lookup: { item_id: @record.id } }, as: :json
    assert_response :not_found
  end
end
