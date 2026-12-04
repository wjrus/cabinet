require "test_helper"

class DiscogsReleaseTest < ActionDispatch::IntegrationTest
  RELEASE_ID = "98765432109876543210".freeze
  SOURCE_URL = "https://example.org/music-source".freeze
  PASSWORD = "synthetic Discogs test password".freeze

  setup do
    @admin = CatalogAccount.create!(email: "discogs-admin@example.org", password: PASSWORD)
    @collection = Collection.create!(name: "Synthetic release collection", visibility: :public, preset: :music)
    sign_in
  end

  test "saves and clears the exact release ID independently of the source URL" do
    post admin_collection_items_path(@collection), params: { item: {
      title: "Sample pressing", discogs_release_id: " #{RELEASE_ID} ", source_url: SOURCE_URL
    } }
    item = @collection.items.sole
    assert_redirected_to edit_admin_collection_item_path(@collection, item)
    assert_equal RELEASE_ID, item.discogs_release_id

    get edit_admin_collection_item_path(@collection, item)
    assert_response :success
    assert_select 'input[name="item[discogs_release_id]"][value=?]', RELEASE_ID

    delete session_path
    get collection_item_path(@collection.slug, item)
    assert_response :success
    assert_select "a[href=?]", "https://www.discogs.com/release/#{RELEASE_ID}", text: "Data provided by Discogs"
    assert_select "a[href=?]", SOURCE_URL, text: "View source record"

    sign_in
    patch admin_collection_item_path(@collection, item), params: { item: { discogs_release_id: " " } }
    assert_redirected_to edit_admin_collection_item_path(@collection, item)
    assert_nil item.reload.discogs_release_id
    assert_equal SOURCE_URL, item.source_url

    delete session_path
    get collection_item_path(@collection.slug, item)
    assert_response :success
    assert_select "a", text: "Data provided by Discogs", count: 0
    assert_select "a[href=?]", SOURCE_URL, text: "View source record"
  end

  test "rejects noncanonical release IDs without replacing the saved reference" do
    item = @collection.items.create!(title: "Sample pressing", discogs_release_id: RELEASE_ID)

    [ "0", "0002", "-12", "1/2", "9" * 21 ].each do |invalid|
      patch admin_collection_item_path(@collection, item), params: { item: { discogs_release_id: invalid } }
      assert_response :unprocessable_content
      assert_equal RELEASE_ID, item.reload.discogs_release_id
    end
  end

  test "other collection types keep their generic item form" do
    collection = Collection.create!(name: "Synthetic stamp collection", preset: :general)
    get new_admin_collection_item_path(collection)
    assert_response :success
    assert_select 'input[name="item[discogs_release_id]"]', count: 0

    post admin_collection_items_path(collection), params: { item: { title: "Sample stamp", discogs_release_id: RELEASE_ID } }
    item = collection.items.sole
    assert_redirected_to edit_admin_collection_item_path(collection, item)
    assert_nil item.discogs_release_id
  end

  private

  def sign_in
    post session_path, params: { email: @admin.email, password: PASSWORD }
    assert_redirected_to admin_root_path
  end
end
