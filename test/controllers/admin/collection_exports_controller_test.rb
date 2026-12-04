require "test_helper"
require "csv"

class Admin::CollectionExportsControllerTest < ActionDispatch::IntegrationTest
  PASSWORD = "synthetic CSV export password".freeze

  setup do
    @admin = CatalogAccount.create!(email: "export-admin@example.org", password: PASSWORD)
    @collection = Collection.create!(name: "Synthetic collection", visibility: :public)
  end

  test "export options and download require an admin for public and private collections" do
    get collection_path(@collection.slug)
    assert_select "a", text: "Export CSV", count: 0
    get new_admin_collection_csv_export_path(@collection)
    assert_redirected_to new_session_path
    get admin_collection_csv_export_path(@collection, format: :csv), params: { include_private_notes: "1" }
    assert_redirected_to new_session_path

    sign_in
    get collection_path(@collection.slug)
    assert_select "a[href=?]", new_admin_collection_csv_export_path(@collection), text: "Export CSV"
    get admin_collection_path(@collection)
    assert_select "a[href=?]", new_admin_collection_csv_export_path(@collection), text: "Export CSV"

    @collection.visibility_private!
    get new_admin_collection_csv_export_path(@collection)
    assert_response :success
    assert_select "form[action=?]", admin_collection_csv_export_path(@collection, format: :csv)
    assert_select 'input[type="checkbox"][name="include_private_notes"]:not([checked])'
    assert_select "a[href=?]", admin_collection_path(@collection), text: "Cancel"
  end

  test "keeps notes out by default and exports item metadata and active custom fields" do
    @collection.update!(schema_fields: [
      { label: "Shelf", kind: "text" }, { label: "Format", kind: "text" },
      { label: "Shelf", kind: "text" }, { label: "Archived", kind: "text", archived: "1" }
    ])
    release_id = "98765432109876543210"
    art_id = "11111111-2222-4333-8444-555555555555"
    description = "A \"quoted\", multiline description.\nSecond line."
    values = @collection.schema_fields.pluck("key").zip([ "A-2", "Special edition", "Upper shelf", "Archived value" ]).to_h
    item = @collection.items.create!(title: "Synthetic sample", creator: "Sample artist", format: "CD", year: 2001,
      barcode: "000111222333", discogs_release_id: release_id, description: description, tracklist: "A1. Example",
      source_url: "https://example.org/release", field_values: values, private_notes: "Synthetic private notes", cover_art_mbid: art_id)
    Collection.create!(name: "Another collection").items.create!(title: "Other collection item")

    sign_in
    get admin_collection_csv_export_path(@collection, format: :csv), params: { q: "does not filter exports" }
    assert_response :success
    assert_equal "text/csv", response.media_type
    assert_match(/attachment.*cabinet-synthetic-collection\.csv/, response.headers.fetch("Content-Disposition"))
    assert_includes response.headers.fetch("Cache-Control"), "no-store"
    assert_equal "no", response.headers.fetch("X-Accel-Buffering")
    assert_nil response.headers["ETag"]
    assert_not_includes response.body, "Synthetic private notes"
    assert_not_includes response.body, "Archived value"
    assert_not_includes response.body, "coverartarchive.org"
    csv = CSV.parse(response.body, headers: true)
    assert_equal 1, csv.size
    assert_not_includes csv.headers, "Private notes"
    assert_equal [ "Shelf", "Format (2)", "Shelf (2)" ], csv.headers.last(3)
    row = csv.first
    assert_equal item.id.to_s, row["Cabinet item ID"]
    assert_equal "000111222333", row["Barcode"]
    assert_equal release_id, row["Discogs release ID"]
    assert_equal art_id, row["MusicBrainz cover art ID"]
    assert_equal description, row["Description"]
    assert_equal "CD", row["Format"]
    assert_equal "Special edition", row["Format (2)"]

    get admin_collection_csv_export_path(@collection, format: :csv), params: { include_private_notes: "1" }
    assert_equal "Synthetic private notes", CSV.parse(response.body, headers: true).first["Private notes"]
  end

  test "formula-like text is neutralized in headers and fields while decimals remain numbers" do
    @collection.update!(schema_fields: [ { label: "＝1+1", kind: "text" }, { label: "Weight", kind: "number" } ])
    values = @collection.active_fields.pluck("key").zip([ "-1+1", "-12.5" ]).to_h
    @collection.items.create!(title: "=1+1", creator: "'+1+1", description: " \t@SUM(1,1)",
      tracklist: "A1. Text, =1+1", field_values: values, private_notes: "\n+1+1")

    sign_in
    get admin_collection_csv_export_path(@collection, format: :csv), params: { include_private_notes: "1" }
    row = CSV.parse(response.body, headers: true).first
    assert_equal "[text] =1+1", row["Title"]
    assert_equal "[text] '+1+1", row["Creator"]
    assert_equal "[text]  \t@SUM(1,1)", row["Description"]
    assert_equal "A1. Text, =1+1", row["Tracklist"]
    assert_equal "[text] \n+1+1", row["Private notes"]
    assert_equal "[text] -1+1", row["[text] ＝1+1"]
    assert_equal "-12.5", row["Weight"]
  end

  test "private collections export every item across batches" do
    @collection.visibility_private!
    records = (1..275).map { |number| { title: "Sample item #{number}" } }
    @collection.items.insert_all!(records)
    sign_in

    get admin_collection_csv_export_path(@collection, format: :csv)
    assert_response :success
    csv = CSV.parse(response.body, headers: true)
    assert_equal 275, csv.size
    assert_equal records.pluck(:title), csv["Title"]
  end

  private

  def sign_in
    post session_path, params: { email: @admin.email, password: PASSWORD }
    assert_redirected_to admin_root_path
  end
end
