require "test_helper"

class CustomFieldsTest < ActionDispatch::IntegrationTest
  setup do
    admin = CatalogAccount.create!(email: "schema-editor@example.org", password: "example schema password")
    post session_path, params: { email: admin.email, password: "example schema password" }
    assert_response :see_other
  end

  test "schema builder applies indexed rows in form order and keeps archived values out of active search and writes" do
    post admin_collections_path, params: { collection: {
      name: "Sample civil tokens", schema_fields: {
        "9" => { key: "", label: "Found on", kind: "date", archived: "0" },
        "3" => { key: "", label: "Mint", kind: "text", archived: "0" }
      }
    } }
    collection = Collection.find_by!(slug: "sample-civil-tokens")
    assert_redirected_to admin_collection_path(collection)
    assert_equal [ "Found on", "Mint" ], collection.active_fields.pluck("label")
    found, mint = collection.active_fields
    key = mint.fetch("key")
    item = collection.items.create!(title: "Example token", field_values: { key => "Pine Harbour" })
    assert_equal [ item ], ItemListing.new(collection, { q: "Pine Harbour" }).items

    patch admin_collection_path(collection), params: { collection: { schema_fields: {
      "3" => mint.merge("archived" => "1", "options" => ""),
      "9" => found.merge("options" => "")
    } } }
    assert_redirected_to admin_collection_path(collection)
    assert_equal [ "Mint", "Found on" ], collection.reload.schema_fields.pluck("label")
    assert_empty ItemListing.new(collection, { q: "Pine Harbour" }).items

    patch admin_collection_item_path(collection, item), params: { item: {
      title: "Renamed token", field_values: { key => "Attempted change" }
    } }
    assert_redirected_to edit_admin_collection_item_path(collection, item)
    assert_equal "Pine Harbour", item.reload.field_values.fetch(key)
  end

  test "blank builder input preserves existing definitions and invalid choice data stays a form error" do
    collection = Collection.create!(name: "Sample magazines", schema_fields: [ { label: "Volume" } ])
    original = collection.active_fields.sole

    patch admin_collection_path(collection), params: { collection: { schema_fields_present: "1" } }
    assert_redirected_to admin_collection_path(collection)
    assert_equal [ original ], collection.reload.active_fields

    patch admin_collection_path(collection), params: { collection: {
      schema_fields_present: "1", schema_fields: { "0" => { label: "Binding", kind: "choice", options: true } }
    } }, as: :json
    assert_response :unprocessable_content
    assert_equal [ original ], collection.reload.active_fields
  end
end
