require "test_helper"

class PublicCollectionActionsTest < ActionDispatch::IntegrationTest
  test "the public collection offers a direct add-item link to its signed-in owner" do
    owner = CatalogAccount.create!(email: "collection-owner@example.org", password: "example collection password")
    collection = owner.collections.create!(name: "Sample postcard collection", visibility: :public)
    private_collection = owner.collections.create!(name: "Private sample postcards", visibility: :private)
    destination = new_my_collection_item_path(collection)

    get collection_path(collection.slug)
    assert_response :success
    assert_select "a[href=?]", destination, count: 0
    get destination
    assert_redirected_to new_session_path

    post session_path, params: { email: owner.email, password: "example collection password" }
    assert_response :see_other

    get collection_path(collection.slug)
    assert_response :success
    assert_includes response.headers.fetch("Cache-Control"), "no-store"
    assert_select "header a[href=?]", destination, text: "Add item", count: 1

    get destination
    assert_response :success
    assert_select "h1", text: "Add item"
    get collection_path(private_collection.slug)
    assert_response :not_found
  end

  test "another account can browse published items and cannot see private covers or owner controls" do
    owner = CatalogAccount.create!(email: "shelf-owner@example.org", password: "example account password")
    visitor = CatalogAccount.create!(email: "shelf-visitor@example.org", password: "example account password")
    collection = owner.collections.create!(name: "Published Shelf", visibility: :public)
    public_item = collection.items.create!(title: "Public catalog entry")
    private_collection = owner.collections.create!(name: "Private Shelf")
    private_item = private_collection.items.create!(title: "Private catalog entry")
    image = Vips::Image.black(32, 32, bands: 3).write_to_buffer(".png")
    private_item.cover.attach(io: StringIO.new(image), filename: "test.png", content_type: "image/png")
    visitor_shelf = visitor.collections.create!(name: "Published Shelf")
    assert_not_equal collection.slug, visitor_shelf.slug

    post session_path, params: { email: visitor.email, password: "example account password" }
    assert_redirected_to my_collections_path
    get my_collections_path
    assert_select "a[href=?]", my_collection_path(visitor_shelf)
    assert_select "a[href=?]", my_collection_path(private_collection), count: 0

    get collection_path(collection.slug)
    assert_response :success
    assert_select "a[href=?]", new_my_collection_item_path(collection), count: 0
    assert_select "a[href=?]", edit_my_collection_path(collection), count: 0

    get collection_item_path(collection.slug, public_item)
    assert_response :success
    assert_select "a[href=?]", edit_my_collection_item_path(collection, public_item), count: 0

    get cover_asset_path(private_item, size: :thumb)
    assert_response :not_found

    post session_path, params: { email: owner.email, password: "example account password" }
    get cover_asset_path(private_item, size: :thumb)
    assert_response :success
    assert_includes response.headers.fetch("Cache-Control"), "no-store"
  ensure
    private_item&.cover&.purge
  end
end
