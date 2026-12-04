require "test_helper"

class CatalogTest < ActionDispatch::IntegrationTest
  PASSWORD = "example catalog password".freeze

  setup do
    @admin = CatalogAccount.create!(email: "catalog@example.com", password: PASSWORD)
  end

  test "browser titles preserve punctuation and literal text" do
    collection = @admin.collections.create!(name: "Morgan's records & mixes <live>", visibility: :public)
    item = collection.items.create!(title: "B-side's notes &amp; reviews")

    get collection_path(collection.slug)
    assert_response :success
    assert_select "head > title", text: "#{collection.name} · Cabinet", count: 1

    get collection_item_path(collection.slug, item)
    assert_response :success
    assert_select "head > title", text: "#{item.title} · Cabinet", count: 1
  end

  test "anonymous visitors cannot catalog and signing out closes the account session" do
    get my_collections_path
    assert_redirected_to new_session_path

    assert_no_difference("Collection.count") do
      post my_collections_path, params: { collection: { name: "Unapproved collection" } }
    end
    assert_redirected_to new_session_path

    post session_path, params: { email: @admin.email, password: "incorrect password" }
    assert_response :unprocessable_entity
    assert_includes response.body, "Email or password is incorrect."

    sign_in
    get my_collections_path
    assert_response :success
    assert_includes response.headers.fetch("Cache-Control"), "no-store"

    delete session_path
    assert_redirected_to root_path
    get my_collections_path
    assert_redirected_to new_session_path
  end

  test "admin catalogs unrelated collections, edits custom fields, and controls publication" do
    sign_in
    post my_collections_path, params: { collection: {
      name: "Synth Records", visibility: "public", preset: "vinyl"
    } }
    records = Collection.find_by!(slug: "synth-records")
    assert_redirected_to my_collection_path(records)

    post my_collections_path, params: { collection: {
      name: "Model Trains", visibility: "private", preset: "general", schema_fields_present: "1",
      schema_fields: { "0" => { label: "Manufacturer", kind: "text" }, "1" => { label: "Series", kind: "text" } }
    } }
    trains = Collection.find_by!(slug: "model-trains")
    manufacturer, series = trains.active_fields.pluck("key")
    assert_redirected_to my_collection_path(trains)

    get new_my_collection_item_path(trains)
    assert_response :success
    assert_select "input[name=?]", "item[field_values][#{manufacturer}]"
    assert_select 'input[name="item[field_values][label]"]', count: 0

    post my_collection_items_path(trains), params: { item: {
      title: "Coastline Locomotive", creator: "North Spur Workshop", format: "HO Scale", year: 1996,
      private_notes: "Drawer token 716", field_values: { manufacturer => " North Spur ", undeclared: "Do not save" }
    } }
    train = trains.items.sole
    assert_redirected_to edit_my_collection_item_path(trains, train)
    assert_equal({ manufacturer => "North Spur" }, train.field_values)

    patch my_collection_item_path(trains, train), params: { item: {
      title: "Coastline Express", field_values: { series => "Bay Window" }
    } }
    assert_redirected_to edit_my_collection_item_path(trains, train)
    assert_equal({ manufacturer => "North Spur", series => "Bay Window" }, train.reload.field_values)

    patch my_collection_item_path(records, train), params: { item: { title: "Wrong collection" } }
    assert_response :not_found
    assert_equal "Coastline Express", train.reload.title

    get my_collection_path(trains), params: { q: "Drawer token 716" }
    assert_response :success
    assert_includes response.body, train.title

    get root_path
    assert_response :success
    assert_includes response.body, records.name
    assert_not_includes response.body, trains.name

    get collection_path(trains.slug)
    assert_response :not_found
    get collection_item_path(trains.slug, train)
    assert_response :not_found

    patch my_collection_path(trains), params: { collection: { visibility: "public" } }
    assert_redirected_to my_collection_path(trains)
    delete session_path

    get collection_path(trains.slug), params: { q: "bay window", format_filter: "HO Scale" }
    assert_response :success
    assert_select ".item-card h2", text: train.title

    get collection_path(trains.slug), params: { q: "Drawer token 716" }
    assert_response :success
    assert_select ".item-card", count: 0
    assert_select "form.item-filters"
    assert_select ".collection-empty-state", text: "No items match these filters"

    get collection_path(records.slug), params: { q: "bay window" }
    assert_response :success
    assert_select ".item-card", count: 0
    assert_select "form.item-filters", count: 0
    assert_select ".collection-empty-state", text: "No items in this collection yet"

    get collection_item_path(trains.slug, train)
    assert_response :success
    assert_select "h1", text: train.title
    assert_select "dd", text: "North Spur"
    assert_select "dd", text: "Bay Window"
    assert_not_includes response.body, "Drawer token 716"
  end

  test "vinyl and compact disc collections expose different entry forms and filters" do
    sign_in
    get new_my_collection_path
    assert_response :success
    assert_select "form[action=?]", my_collections_path, count: 0
    assert_select "a[href=?]", new_my_collection_path(preset: :vinyl), text: "Vinyl"
    assert_select "a[href=?]", new_my_collection_path(preset: :compact_disc), text: "Compact Disc"

    get new_my_collection_path, params: { preset: "vinyl" }
    assert_response :success
    assert_select 'input[name="collection[preset]"][value="vinyl"]'
    assert_select 'input[value="Catalog number"]'
    assert_select 'input[name="collection[format_choices][]"]', count: 0
    assert_select 'select[name="collection[visibility]"] option[value="private"][selected]', text: "Private"
    records = @admin.collections.create!(name: "Record Shelf", visibility: :public, preset: :vinyl)
    discs = @admin.collections.create!(name: "CD Shelf", visibility: :public, preset: :compact_disc)

    get new_my_collection_item_path(records)
    assert_select 'label[for="item_format"]', text: "Record size"
    assert_select 'select[name="item[format]"]' do
      assert_select 'option[value]:not([value=""])', count: 3
      [ "12″ Vinyl", "10″ Vinyl", "7″ Vinyl" ].each do |size|
        assert_select "option[value=?][data-musicbrainz-formats]", size, text: size
      end
    end
    assert_select '[data-cover-auto-select-value="true"]', count: 2

    get new_my_collection_item_path(discs)
    assert_select 'label[for="item_format"]', text: "Release type"
    assert_select 'select[name="item[format]"]' do
      [ "Album", "EP", "Single", "Compilation", "Box Set", "Other CD" ].each do |type|
        assert_select "option[value=?]:not([data-musicbrainz-formats])", type, text: type
      end
      assert_select 'option[value="7″ Vinyl"]', count: 0
    end
    assert_select '[data-cover-auto-select-value="false"]', count: 2

    post my_collection_items_path(records), params: { item: { title: "Harbor Lights", format: "7″ Vinyl" } }
    assert_response :see_other
    [ [ "Northbound", "Album" ], [ "Southbound", "EP" ] ].each do |title, format|
      post my_collection_items_path(discs), params: { item: { title: title, format: format } }
      assert_response :see_other
    end

    assert_no_difference("Item.count") do
      post my_collection_items_path(records), params: { item: { title: "CD in the record shelf", format: "Album" } }
      assert_response :unprocessable_content
      post my_collection_items_path(discs), params: { item: { title: "Record in the CD shelf", format: "7″ Vinyl" } }
      assert_response :unprocessable_content
    end

    get collection_path(discs.slug), params: { format_filter: "Album" }
    assert_response :success
    assert_select 'label[for="format_filter"]', text: "Release type"
    assert_select ".item-card h2", count: 1, text: "Northbound"
    assert_select 'select[name="format_filter"] option', text: "EP"
    assert_select 'select[name="format_filter"] option', text: "7″ Vinyl", count: 0
  end

  test "front and back covers use controlled WebP routes and follow collection visibility" do
    collection = @admin.collections.create!(name: "Listening Shelf", visibility: :private, preset: :vinyl)
    sign_in

    post my_collection_items_path(collection), params: { item: {
      title: "Parallel Lines", cover: png_upload(700, 350, "front.png"), back_cover: png_upload(350, 700, "back.png")
    } }
    item = collection.items.sole
    assert_redirected_to edit_my_collection_item_path(collection, item)
    assert_equal "image/webp", item.cover.blob.content_type
    assert_equal "image/webp", item.back_cover.blob.content_type

    front = cover_asset_path(item, size: :thumb)
    back = cover_asset_path(item, size: :thumb, side: :back)
    get edit_my_collection_item_path(collection, item)
    assert_response :success
    assert_select 'input[type="file"][name="item[cover]"]#item_cover'
    assert_select 'input[type="file"][name="item[back_cover]"]#item_back_cover'
    assert_select "img[src=?]", front
    assert_select "img[src=?]", back

    get front
    assert_webp(480, 240)
    assert_includes response.headers.fetch("Cache-Control"), "no-store"
    get back
    assert_webp(240, 480)
    assert_includes response.headers.fetch("Cache-Control"), "no-store"

    delete session_path
    get front
    assert_response :not_found
    get back
    assert_response :not_found

    signed_id = item.back_cover.blob.signed_id
    get "/rails/active_storage/blobs/redirect/#{signed_id}/cover.webp"
    assert_response :not_found
    get "/rails/active_storage/blobs/proxy/#{signed_id}/cover.webp"
    assert_response :not_found

    collection.visibility_public!
    get collection_item_path(collection.slug, item)
    assert_response :success
    assert_select "img[src=?]", cover_asset_path(item, size: :detail)
    assert_select "img[src=?]", cover_asset_path(item, size: :detail, side: :back)
    get back
    assert_webp(240, 480)
    etag = response.headers.fetch("ETag")
    get back, headers: { "If-None-Match" => etag }
    assert_response :not_modified

    collection.visibility_private!
    get back, headers: { "If-None-Match" => etag }
    assert_response :not_found
  ensure
    item&.cover&.purge
    item&.back_cover&.purge
  end

  test "rejects a mislabeled image without creating an item" do
    collection = @admin.collections.create!(name: "Listening Shelf", preset: :vinyl)
    sign_in
    mislabeled = Rack::Test::UploadedFile.new(StringIO.new("Plain text instead of an image"), "image/png", original_filename: "cover.png")

    assert_no_difference("Item.count") do
      post my_collection_items_path(collection), params: { item: { title: "Side A", back_cover: mislabeled } }
    end

    assert_response :unprocessable_entity
    assert_includes response.body, "must be a JPEG, PNG or WebP image"
  end

  private

  def sign_in
    post session_path, params: { email: @admin.email, password: PASSWORD }
    assert_redirected_to my_collections_path
  end

  def png_upload(width, height, filename)
    png = Vips::Image.black(width, height, bands: 3).write_to_buffer(".png")
    Rack::Test::UploadedFile.new(StringIO.new(png), "image/png", original_filename: filename)
  end

  def assert_webp(width, height)
    assert_response :success
    assert_equal "image/webp", response.media_type
    assert_equal "WEBP", response.body.byteslice(8, 4)
    image = Vips::Image.new_from_buffer(response.body, "")
    assert_equal [ width, height ], [ image.width, image.height ]
  end
end
