require "test_helper"

class CollectionSchemaTest < ActiveSupport::TestCase
  setup do
    @owner = CatalogAccount.create!(email: "schema-owner@example.org", password: "example schema password")
  end

  test "legacy field definitions and music lookup keys remain active text fields" do
    old = @owner.collections.create!(name: "Sample record sleeves", preset: "vinyl", field_definitions: [
      { "key" => "catalog_number", "label" => "Catalog number" }
    ])
    assert_equal [ "catalog_number" ], old.active_fields.pluck("key")
    assert_equal "text", old.active_fields.sole.fetch("kind")

    fresh = @owner.collections.create!(name: "Sample discs", preset: "compact_disc")
    assert_includes fresh.active_fields.pluck("key"), "catalog_number"
  end

  test "schema preserves stable identities through rename, reordering, archive and restore" do
    collection = @owner.collections.create!(name: "Sample specimens", schema_fields: [
      { label: "Shape", kind: "text" }, { label: "Length", kind: "number" }
    ])
    shape, length = collection.active_fields
    item = collection.items.create!(title: "Sample item", field_values: { shape.fetch("key") => "Round", length.fetch("key") => "1.5" })

    collection.update!(schema_fields: [ length, shape.merge("label" => "Outline", "archived" => "1") ])
    assert_equal [ length.fetch("key") ], collection.reload.active_fields.pluck("key")
    assert_equal [ "Length", "Outline" ], collection.schema_fields.pluck("label")
    assert_equal "Round", item.reload.field_values.fetch(shape.fetch("key"))

    collection.update!(schema_fields: [ shape.merge("label" => "Outline", "archived" => "0") ])
    assert_equal [ shape.fetch("key"), length.fetch("key") ], collection.reload.active_fields.pluck("key")
    assert_equal "Round", item.reload.field_values.fetch(shape.fetch("key"))
  end

  test "rejects submitted unknown identities and changes to a saved field type" do
    collection = @owner.collections.create!(name: "Sample maps", schema_fields: [ { label: "Region", kind: "text" } ])
    identity = collection.active_fields.sole

    assert_not collection.update(schema_fields: [ identity.merge("kind" => "date") ])
    assert_includes collection.errors[:schema_fields], "cannot change the type of Region"
    collection.reload
    assert_not collection.update(schema_fields: [ identity.merge("key" => "unrecognized") ])
    assert_equal [ identity ], collection.reload.active_fields
  end

  test "validates choice metadata and retains legacy choices on existing items" do
    collection = @owner.collections.create!(name: "Sample materials", schema_fields: [
      { label: "Surface", kind: "choice", options: "Matte\nGloss\n" }
    ])
    field = collection.active_fields.sole
    key = field.fetch("key")
    item = collection.items.create!(title: "Panel", field_values: { key => "Gloss" })

    assert_not collection.update(schema_fields: [ field.merge("options" => "Matte\nmatte") ])
    collection.update!(schema_fields: [ field.merge("options" => "Matte\nSatin") ])
    assert item.update(title: "Renamed panel")
    assert_equal "Gloss", item.reload.field_values.fetch(key)
    assert_not collection.items.build(title: "New panel", field_values: { key => "Gloss" }).valid?
    assert item.update(field_values: { key => "Satin" })
  end

  test "validates decimal numbers and Gregorian calendar dates without changing their storage format" do
    collection = @owner.collections.create!(name: "Sample leaves", schema_fields: [
      { label: "Width", kind: "number" }, { label: "Collected on", kind: "date" }
    ])
    width, date = collection.active_fields.pluck("key")
    item = collection.items.build(title: "Red leaf", field_values: { width => "not a number", date => "2025-02-29" })

    assert_not item.valid?
    assert_includes item.errors[:base], "Width must be a decimal number of up to 40 characters"
    assert_includes item.errors[:base], "Collected on must be a valid calendar date"
    item.update!(field_values: { width => "-12.50", date => "2024-02-29" })
    assert_equal({ width => "-12.50", date => "2024-02-29" }, item.reload.field_values)
  end
end
