require "test_helper"

class CoverArtTest < ActionDispatch::IntegrationTest
  ART_MBID = "11111111-2222-4333-8444-555555555555".freeze
  OTHER_MBID = "66666666-7777-4888-8999-aaaaaaaaaaaa".freeze
  ART_URL = "https://coverartarchive.org/release/#{ART_MBID}/front-250".freeze
  PASSWORD = "synthetic cover art test password".freeze

  setup do
    @admin = CatalogAccount.create!(email: "cover-art-admin@example.org", password: PASSWORD)
    @collection = @admin.collections.create!(name: "Synthetic cover art collection", visibility: :public, preset: :vinyl)
  end

  test "shows saved art to its owner before requiring public display opt-in" do
    sign_in
    post my_collection_items_path(@collection), params: { item: { title: "Sample release", cover_art_mbid: ART_MBID } }
    item = @collection.items.sole
    assert_redirected_to edit_my_collection_item_path(@collection, item)
    assert_not item.public_cover_art?

    get edit_my_collection_item_path(@collection, item)
    assert_select 'input[type="hidden"][name="item[cover_art_mbid]"][value=?]', ART_MBID
    assert_select 'img[data-music-lookup-target="coverArtPreview"][src=?][referrerpolicy="no-referrer"]', ART_URL
    assert_select 'input[name="item[public_cover_art]"][type="checkbox"]:not([checked])'

    delete session_path
    get collection_item_path(@collection.slug, item)
    assert_response :success
    assert_select "img[src=?]", ART_URL, count: 0
    get collection_path(@collection.slug)
    assert_select "img[src=?]", ART_URL, count: 0

    sign_in
    patch my_collection_item_path(@collection, item), params: { item: { public_cover_art: "1" } }
    assert_redirected_to edit_my_collection_item_path(@collection, item)
    delete session_path
    get collection_item_path(@collection.slug, item)
    assert_response :success
    assert_select 'img[src=?][referrerpolicy="no-referrer"]', ART_URL
    assert_select "figcaption", text: "Cover Art Archive"
    image_policy = response.headers.fetch("Content-Security-Policy").split("; ").find { |rule| rule.start_with?("img-src ") }
    allowed_sources = %w[
      'self' blob: data: https://coverartarchive.org https://archive.org https://*.archive.org https://i.discogs.com
      https://lh3.googleusercontent.com https://lh4.googleusercontent.com https://lh5.googleusercontent.com https://lh6.googleusercontent.com
    ]
    assert_equal allowed_sources.sort, image_policy.split.drop(1).sort
    get collection_path(@collection.slug)
    assert_select 'img[src=?][referrerpolicy="no-referrer"]', ART_URL
  end

  test "uploaded front cover takes precedence and uploaded back cover remains available" do
    item = @collection.items.create!(title: "Sample release", cover_art_mbid: ART_MBID, public_cover_art: true)
    attach_cover(item.back_cover)

    get collection_item_path(@collection.slug, item)
    assert_select "img[src=?]", ART_URL
    assert_select "img[src=?]", cover_asset_path(item, size: :detail, side: :back)

    attach_cover(item.cover)
    get collection_item_path(@collection.slug, item)
    assert_select "img[src=?]", cover_asset_path(item, size: :detail)
    assert_select "img[src=?]", cover_asset_path(item, size: :detail, side: :back)
    assert_select "img[src=?]", ART_URL, count: 0
    get collection_path(@collection.slug)
    assert_select "img[src=?]", cover_asset_path(item, size: :thumb)
    assert_select "img[src=?]", ART_URL, count: 0

    sign_in
    get edit_my_collection_item_path(@collection, item)
    assert_select '[data-music-lookup-target="coverArtSettings"][data-local-front="true"]'
    assert_select 'img[data-music-lookup-target="coverArtPreview"][hidden]:not([src])'
  ensure
    item&.cover&.purge
    item&.back_cover&.purge
  end

  test "changing artwork without opting in resets public display and clearing removes the reference" do
    item = @collection.items.create!(title: "Sample release", cover_art_mbid: ART_MBID, public_cover_art: true)
    sign_in
    patch my_collection_item_path(@collection, item), params: { item: { cover_art_mbid: " #{OTHER_MBID.upcase} " } }
    assert_redirected_to edit_my_collection_item_path(@collection, item)
    assert_equal OTHER_MBID, item.reload.cover_art_mbid
    assert_not item.public_cover_art?

    patch my_collection_item_path(@collection, item), params: { item: { cover_art_mbid: "https://example.org/image" } }
    assert_response :unprocessable_content
    assert_equal OTHER_MBID, item.reload.cover_art_mbid

    patch my_collection_item_path(@collection, item), params: { item: { cover_art_mbid: "", public_cover_art: "1" } }
    assert_redirected_to edit_my_collection_item_path(@collection, item)
    assert_nil item.reload.cover_art_mbid
    assert_not item.public_cover_art?
  end

  private

  def sign_in
    post session_path, params: { email: @admin.email, password: PASSWORD }
    assert_redirected_to my_collections_path
  end

  def attach_cover(attachment)
    png = Vips::Image.black(10, 10).write_to_buffer(".png")
    attachment.attach(io: StringIO.new(png), filename: "cover.png", content_type: "image/png")
  end
end
