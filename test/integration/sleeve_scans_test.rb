require "test_helper"

class SleeveScansTest < ActionDispatch::IntegrationTest
  PASSWORD = "synthetic sleeve scanner test password".freeze

  setup do
    @account = CatalogAccount.create!(email: "sleeve-scans@example.org", password: PASSWORD)
    @collection = @account.collections.create!(name: "Test record shelf", preset: :vinyl)
  end

  teardown do
    @collection.items.with_covers.each do |item|
      item.cover.purge
      item.back_cover.purge
    end
  end

  test "requires sign in and scopes both browsing and saving to the owner's vinyl collection" do
    get items_my_collection_sleeve_scan_path(@collection)
    assert_redirected_to new_session_path

    sign_in
    other_owner = CatalogAccount.create!(email: "another-scanner@example.org", password: PASSWORD)
    other_collection = other_owner.collections.create!(name: "Another record shelf", preset: :vinyl)
    other_item = other_collection.items.create!(title: "Another release")
    cds = @account.collections.create!(name: "Test CD shelf", preset: :compact_disc)

    get items_my_collection_sleeve_scan_path(other_collection)
    assert_response :not_found
    get my_collection_sleeve_scan_path(cds)
    assert_response :not_found
    patch my_collection_sleeve_scan_path(@collection), params: { item_id: other_item.id, item: { cover: image_upload } }
    assert_response :not_found
    post my_collection_sleeve_scan_path(other_collection), params: { item: { title: "Unexpected release", cover: image_upload } }
    assert_response :not_found
  end

  test "finds vinyl by title and artist, catalog number, formatted barcode or exact Discogs ID" do
    sign_in
    single = @collection.items.create!(title: "Harbor Light", creator: "River Glass", format: "7″ Vinyl", barcode: "12345",
      year: 1980, discogs_release_id: "47016", field_values: { "catalog_number" => "H-77", "pressing" => "Test pressing" },
      private_notes: "Test private notes", cover_art_mbid: "11111111-2222-4333-8444-555555555555")
    legacy = @collection.items.create!(title: "Harbor Light", creator: "River Glass", format: "")

    get items_my_collection_sleeve_scan_path(@collection), params: { q: "river light", format_filter: "7″ Vinyl", missing: "1" }
    assert_response :success
    result = response.parsed_body.fetch("items").sole
    assert_equal({ "id" => single.id, "title" => "Harbor Light", "creator" => "River Glass", "format" => "7″ Vinyl",
      "year" => 1980, "barcode" => "12345", "catalog_number" => "H-77", "discogs_release_id" => "47016",
      "front" => false, "back" => false, "edit_url" => edit_my_collection_item_path(@collection, single) }, result)

    [ "h-77", "12-345", "47016" ].each do |query|
      get items_my_collection_sleeve_scan_path(@collection), params: { q: query }
      assert_response :success
      assert_equal [ single.id ], response.parsed_body.fetch("items").pluck("id")
    end

    get items_my_collection_sleeve_scan_path(@collection), params: { format_filter: "unspecified" }
    assert_equal [ legacy.id ], response.parsed_body.fetch("items").pluck("id")
  end

  test "paginates the missing photo queue and excludes only items with both sleeve photos" do
    sign_in
    51.times { |index| @collection.items.create!(title: "Test release #{index.to_s.rjust(2, '0')}") }
    complete = @collection.items.create!(title: "Already scanned")
    partial = @collection.items.create!(title: "One side scanned")
    attach_photo(complete.cover)
    attach_photo(complete.back_cover)
    attach_photo(partial.cover)

    get items_my_collection_sleeve_scan_path(@collection), params: { missing: "1" }
    assert_response :success
    first_page = response.parsed_body
    assert first_page.fetch("more")
    assert_equal 50, first_page.fetch("items").size
    assert_equal [ true, false ], first_page.fetch("items").first.values_at("front", "back")

    get items_my_collection_sleeve_scan_path(@collection), params: { missing: "1", page: "2" }
    assert_response :success
    last_page = response.parsed_body
    assert_not last_page.fetch("more")
    ids = (first_page.fetch("items") + last_page.fetch("items")).pluck("id")
    assert_equal 52, ids.uniq.size
    assert_includes ids, partial.id
    assert_not_includes ids, complete.id
  end

  test "creates an item with optimized sleeve photos and requires at least one image" do
    sign_in
    path = my_collection_sleeve_scan_path(@collection)
    scan_id = SecureRandom.uuid

    assert_no_difference "Item.count" do
      post path, params: { scan_id:, item: { title: "No photo", format: "12″ Vinyl" } }
      assert_response :unprocessable_content
    end

    assert_difference "Item.count" do
      post path, params: { scan_id:, item: { title: "New record", creator: "Test Quartet", format: "10″ Vinyl", cover: image_upload, back_cover: image_upload } }
      assert_response :created
    end

    item = @collection.items.sole
    assert_equal [ item.id, true, true ], response.parsed_body.fetch("item").values_at("id", "front", "back")
    assert_equal [ "New record", "Test Quartet", "10″ Vinyl" ], [ item.title, item.creator, item.format ]
    [ item.cover, item.back_cover ].each do |attachment|
      assert_equal "image/webp", attachment.content_type
      assert_equal "WEBP", attachment.download.byteslice(8, 4)
    end
  end

  test "rejects a missing or malformed new scan identifier" do
    sign_in

    [ nil, "not-a-uuid" ].each do |scan_id|
      assert_no_difference "Item.count" do
        post my_collection_sleeve_scan_path(@collection), params: { scan_id:, item: { title: "Unkeyed record", cover: image_upload } }
        assert_response :unprocessable_content
      end
    end
  end

  test "replays creation within one collection without overwriting the original title or photo" do
    sign_in
    scan_id = SecureRandom.uuid
    another_collection = @account.collections.create!(name: "Second record shelf", preset: :vinyl)
    another_collection.items.create!(title: "Unrelated record", sleeve_scan_id: scan_id)
    path = my_collection_sleeve_scan_path(@collection)

    post path, params: { scan_id:, item: { title: "First title", cover: image_upload } }
    assert_response :created
    item = @collection.items.sole
    original_front = item.cover.blob.id

    assert_no_difference [ "Item.count", "ActiveStorage::Blob.count" ] do
      post path, params: { scan_id: scan_id.upcase, item: { title: "Second title", cover: image_upload, back_cover: image_upload } }
      assert_response :success
    end

    assert response.parsed_body.fetch("replayed")
    assert_equal item.id, response.parsed_body.dig("item", "id")
    assert_equal "First title", item.reload.title
    assert_equal original_front, item.cover.blob.id
    assert_not item.back_cover.attached?
  end

  test "validates both photos and replaces only expressly cleared sides without changing metadata" do
    sign_in
    item = @collection.items.create!(title: "Original title", creator: "Test Quartet", format: "12″ Vinyl")
    attach_photo(item.back_cover)
    original_back = item.back_cover.blob.id
    path = my_collection_sleeve_scan_path(@collection)
    invalid = Rack::Test::UploadedFile.new(StringIO.new("Plain text"), "image/png", original_filename: "cover.png")

    assert_no_difference "ActiveStorage::Blob.count" do
      patch path, params: { item_id: item.id, replace: [ "back" ], item: { cover: image_upload, back_cover: invalid } }
      assert_response :unprocessable_content
    end
    assert_match "back photo", response.parsed_body.fetch("error")
    assert_not item.reload.cover.attached?
    assert_equal original_back, item.back_cover.blob.id

    patch path, params: { item_id: item.id, replace: [ "front" ], item: { cover: image_upload, back_cover: image_upload } }
    assert_response :conflict
    assert_equal [ false, true ], response.parsed_body.fetch("item").values_at("front", "back")
    assert_not item.reload.cover.attached?
    assert_equal original_back, item.back_cover.blob.id

    patch path, params: { item_id: item.id, replace: [ "back" ], item: { title: "Changed", creator: "Changed", format: "7″ Vinyl", cover: image_upload, back_cover: image_upload } }
    assert_response :success
    assert_equal [ true, true ], response.parsed_body.fetch("item").values_at("front", "back")
    item.reload
    assert_not_equal original_back, item.back_cover.blob.id
    assert_equal [ "Original title", "Test Quartet", "12″ Vinyl" ], [ item.title, item.creator, item.format ]
  end

  test "keeps existing photos and cleans the earlier upload if storage rejects the second photo" do
    sign_in
    item = @collection.items.create!(title: "Original title")
    attach_photo(item.cover)
    original_front = item.cover.blob.id
    service = ActiveStorage::Blob.service
    upload = service.method(:upload)
    uploaded_key = nil

    service.define_singleton_method(:upload) do |key, io, **options|
      raise ActiveStorage::IntegrityError if uploaded_key

      upload.call(key, io, **options)
      uploaded_key = key
    end

    assert_no_difference "ActiveStorage::Blob.count" do
      patch my_collection_sleeve_scan_path(@collection), params: { item_id: item.id, replace: [ "front" ], item: { cover: image_upload, back_cover: image_upload } }
      assert_response :service_unavailable
    end

    assert_equal original_front, item.reload.cover.blob.id
    assert_not item.back_cover.attached?
    assert_not service.exist?(uploaded_key)
  ensure
    service.singleton_class.remove_method(:upload) if service
  end

  private

  def sign_in
    post session_path, params: { email: @account.email, password: PASSWORD }
    assert_redirected_to my_collections_path
  end

  def image_upload
    Rack::Test::UploadedFile.new(StringIO.new(png), "image/png", original_filename: "sleeve.png")
  end

  def attach_photo(attachment)
    attachment.attach(io: StringIO.new(png), filename: "sleeve.png", content_type: "image/png")
  end

  def png
    Vips::Image.black(12, 12, bands: 3).write_to_buffer(".png")
  end
end
