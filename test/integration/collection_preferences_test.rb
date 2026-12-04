require "test_helper"

class CollectionPreferencesTest < ActionDispatch::IntegrationTest
  PASSWORD = "synthetic collection preference password"

  setup do
    @owner = CatalogAccount.create!(email: "preference-owner@example.org", password: PASSWORD)
    @collection = @owner.collections.create!(name: "Sample record shelf", preset: :vinyl, visibility: :public)
    @collection.items.create!(title: "Sample pressing", format: "12″ Vinyl")
  end

  test "signed-in browsing saves separate Grid and List page sizes for future visits" do
    sign_in(@owner)
    patch collection_preference_path, params: { collection_id: @collection.id, view: "grid", per_page: "40", page: "3", q: "Sample", sort: "title" }
    assert_redirected_to collection_path(@collection.slug, per_page: 40, q: "Sample", sort: "title", view: "grid")

    patch collection_preference_path, params: { collection_id: @collection.id, view: "list", per_page: "100" }
    assert_redirected_to collection_path(@collection.slug, per_page: 100, view: "list")
    assert_equal [ "list", 40, 100 ], @owner.reload.attributes.values_at("collection_view", "grid_page_size", "list_page_size")

    delete session_path
    sign_in(@owner)
    get collection_path(@collection.slug)
    assert_select ".collection-item-list"
    assert_select 'button[name="per_page"][value="100"][aria-pressed="true"]', count: 1

    patch collection_preference_path, params: { collection_id: @collection.id, view: "grid" }
    assert_redirected_to collection_path(@collection.slug, per_page: 40, view: "grid")
    get collection_path(@collection.slug)
    assert_select ".item-grid"
    assert_select 'button[name="per_page"][value="40"][aria-pressed="true"]', count: 1

    get my_collection_path(@collection)
    assert_select 'button[name="per_page"][value="100"][aria-pressed="true"]', count: 1
  end

  test "only the current account's supported preferences can be written" do
    path = collection_preference_path
    patch path, params: { collection_id: @collection.id, view: "list", per_page: "50" }
    assert_redirected_to new_session_path

    another_account = CatalogAccount.create!(email: "preference-visitor@example.org", password: PASSWORD)
    sign_in(another_account)
    patch path, params: { collection_id: @collection.id, view: "grid", per_page: "100" }
    assert_response :unprocessable_content
    patch path, params: { collection_id: @collection.id, view: "list", per_page: "50", surface: "catalog" }
    assert_response :not_found

    patch path, params: { collection_id: @collection.id, view: "list", per_page: "50", owner_id: @owner.id }
    assert_response :see_other
    assert_equal [ "list", 50 ], another_account.reload.attributes.values_at("collection_view", "list_page_size")
    assert_equal [ "grid", 25 ], @owner.reload.attributes.values_at("collection_view", "list_page_size")
  end

  test "guest page sizes are isolated to the current request" do
    get collection_path(@collection.slug), params: { view: "list", per_page: "50" }
    assert_select 'form[action=?][method="get"] button[name="per_page"][value="50"][aria-pressed="true"]', collection_path(@collection.slug), count: 1

    get collection_path(@collection.slug), params: { view: "list", per_page: "40" }
    assert_select 'button[name="per_page"][value="25"][aria-pressed="true"]', count: 1
    assert_select 'button[name="per_page"][value="40"]', count: 0
    assert_equal 25, @owner.reload.list_page_size
  end

  private

  def sign_in(account)
    post session_path, params: { email: account.email, password: PASSWORD }
    assert_redirected_to my_collections_path
  end
end
