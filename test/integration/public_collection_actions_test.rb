require "test_helper"

class PublicCollectionActionsTest < ActionDispatch::IntegrationTest
  test "the public collection offers a direct add-item link to signed-in admins" do
    collection = Collection.create!(name: "Sample postcard collection", visibility: :public)
    private_collection = Collection.create!(name: "Private sample postcards", visibility: :private)
    destination = new_admin_collection_item_path(collection)

    get collection_path(collection.slug)
    assert_response :success
    assert_select "a[href=?]", destination, count: 0
    get destination
    assert_redirected_to new_session_path

    admin = CatalogAccount.create!(email: "collection-admin@example.org", password: "example collection password")
    post session_path, params: { email: admin.email, password: "example collection password" }
    assert_response :see_other

    get collection_path(collection.slug)
    assert_response :success
    assert_select "header a[href=?]", destination, text: "Add item", count: 1

    get destination
    assert_response :success
    assert_select "h1", text: "Add item"
    get collection_path(private_collection.slug)
    assert_response :not_found
  end
end
