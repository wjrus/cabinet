require "test_helper"

class CustomFieldsTest < ActionDispatch::IntegrationTest
  setup do
    @account = CatalogAccount.create!(email: "schema-editor@example.org", password: "example schema password")
    post session_path, params: { email: @account.email, password: "example schema password" }
    assert_response :see_other
  end

  test "schema builder applies indexed rows in form order and keeps archived values out of active search and writes" do
    post my_collections_path, params: { collection: {
      name: "Sample civil tokens", preset: :general, schema_fields: {
        "9" => { key: "", label: "Found on", kind: "date", archived: "0" },
        "3" => { key: "", label: "Mint", kind: "text", archived: "0" }
      }
    } }
    collection = Collection.find_by!(slug: "sample-civil-tokens")
    assert_redirected_to my_collection_path(collection)
    assert_equal [ "Found on", "Mint" ], collection.active_fields.pluck("label")
    found, mint = collection.active_fields
    key = mint.fetch("key")
    item = collection.items.create!(title: "Example token", field_values: { key => "Pine Harbour" })
    assert_equal [ item ], ItemListing.new(collection, { q: "Pine Harbour" }).items

    patch my_collection_path(collection), params: { collection: { schema_fields: {
      "3" => mint.merge("archived" => "1", "options" => ""),
      "9" => found.merge("options" => "")
    } } }
    assert_redirected_to my_collection_path(collection)
    assert_equal [ "Mint", "Found on" ], collection.reload.schema_fields.pluck("label")
    assert_empty ItemListing.new(collection, { q: "Pine Harbour" }).items

    patch my_collection_item_path(collection, item), params: { item: {
      title: "Renamed token", field_values: { key => "Attempted change" }
    } }
    assert_redirected_to edit_my_collection_item_path(collection, item)
    assert_equal "Pine Harbour", item.reload.field_values.fetch(key)
  end

  test "blank builder input preserves existing definitions and invalid choice data stays a form error" do
    collection = @account.collections.create!(name: "Sample magazines", schema_fields: [ { label: "Volume" } ])
    original = collection.active_fields.sole

    patch my_collection_path(collection), params: { collection: { schema_fields_present: "1" } }
    assert_redirected_to my_collection_path(collection)
    assert_equal [ original ], collection.reload.active_fields

    patch my_collection_path(collection), params: { collection: {
      schema_fields_present: "1", schema_fields: { "0" => { label: "Binding", kind: "choice", options: true } }
    } }, as: :json
    assert_response :unprocessable_content
    assert_equal [ original ], collection.reload.active_fields
  end

  test "vinyl settings submit all standard fields at both custom field limits" do
    custom_fields = Array.new(Collection::MAX_FIELDS) do |index|
      { "key" => "field_#{index}", "label" => "Sample field #{index}", "kind" => "text", "archived" => index >= Collection::MAX_ACTIVE_FIELDS }
    end
    collection = @account.collections.create!(name: "Full record schema", preset: :vinyl, field_definitions: custom_fields)

    get edit_my_collection_path(collection)
    assert_response :success
    assert_select "ul.schema-builder-list > li[data-schema-standard]", count: Collection::VINYL_FIELDS.size
    assert_select "ul.schema-builder-list > li:not([data-schema-standard])", count: Collection::MAX_FIELDS

    rows = collection.schema_fields.each_with_index.to_h do |field, index|
      archived = field.fetch("archived") || field.fetch("key") == "styles"
      [ index.to_s, field.merge("archived" => archived ? "1" : "0", "options" => "") ]
    end
    patch my_collection_path(collection), params: { collection: { schema_fields: rows } }
    assert_redirected_to my_collection_path(collection)
    assert_equal rows.values.pluck("key"), collection.reload.field_definitions.pluck("key")
    assert_not_includes collection.active_fields.pluck("key"), "styles"

    rows.values.find { |field| field.fetch("key") == "styles" }["archived"] = "0"
    patch my_collection_path(collection), params: { collection: { schema_fields: rows } }
    assert_redirected_to my_collection_path(collection)
    assert_includes collection.reload.active_fields.pluck("key"), "styles"

    rows.fetch(Collection::MAX_ACTIVE_FIELDS.to_s)["archived"] = "0"
    patch my_collection_path(collection), params: { collection: { schema_fields: rows } }
    assert_response :unprocessable_content
    assert_match "up to #{Collection::MAX_ACTIVE_FIELDS} active custom fields", response.body
  end
end
