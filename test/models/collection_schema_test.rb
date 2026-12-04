require "test_helper"

class CollectionSchemaTest < ActiveSupport::TestCase
  setup do
    @owner = CatalogAccount.create!(email: "schema-owner@example.org", password: "example schema password")
  end

  test "existing and new vinyl collections have standard fields alongside their saved definitions" do
    old = @owner.collections.create!(name: "Sample record sleeves", preset: "vinyl", field_definitions: [
      { "key" => "catalog_number", "label" => "Catalog code" },
      { "key" => "label", "label" => "Imprint", "archived" => true },
      { "key" => "field_custom", "label" => "Edition" }
    ])
    vinyl = @owner.collections.create!(name: "New record sleeves", preset: :vinyl)
    standard_keys = %w[label catalog_number country pressing release_date disc_count playback_speed edition matrix_runout genres styles]
    assert_equal standard_keys, vinyl.active_fields.pluck("key")
    assert_equal [ "text" ], vinyl.active_fields.pluck("kind").uniq
    assert_equal [ "catalog_number", "label", "field_custom" ], old.reload.field_definitions.pluck("key")
    assert_equal [ "catalog_number", "field_custom", *standard_keys.excluding("label", "catalog_number") ], old.active_fields.pluck("key")
    assert_equal "Catalog code", old.active_fields.first.fetch("label")
    assert_equal "Imprint", old.schema_fields.find { |field| field.fetch("key") == "label" }.fetch("label")

    discs = @owner.collections.create!(name: "Sample discs", preset: :compact_disc)
    assert_equal %w[label catalog_number country pressing], discs.active_fields.pluck("key")
  end

  test "archiving and restoring a vinyl default preserves the item value" do
    collection = @owner.collections.create!(name: "Existing records", preset: :vinyl, field_definitions: [
      { "key" => "pressing", "label" => "Pressing" }
    ])
    item = collection.items.create!(title: "Sample record", field_values: { "release_date" => "1975-02" })
    release_date = collection.active_fields.find { |field| field.fetch("key") == "release_date" }

    collection.update!(schema_fields: [ release_date.merge("archived" => "1") ])
    assert_not_includes collection.reload.active_fields.pluck("key"), "release_date"
    assert_equal "1975-02", item.reload.field_values.fetch("release_date")

    collection.update!(schema_fields: [ release_date ])
    assert_includes collection.reload.active_fields.pluck("key"), "release_date"
    assert_equal "1975-02", item.reload.field_values.fetch("release_date")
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
