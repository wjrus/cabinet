require "test_helper"

class DiscogsCoverPreviewsTest < ActionDispatch::IntegrationTest
  PASSWORD = "synthetic preview test password"
  RELEASE_ID = "987651234"
  THUMBNAIL = "https://i.discogs.com/synthetic-signature/sample.jpeg"
  ARCHIVE_RELEASE = "8d4ac319-cb2f-4afe-abde-46f4cd30024c"

  setup do
    @previous_token = ENV["DISCOGS_TOKEN"]
    ENV["DISCOGS_TOKEN"] = "synthetic-preview-token"
    @previous_cache = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    @owner = CatalogAccount.create!(email: "preview-owner@example.org", password: PASSWORD)
    @collection = @owner.collections.create!(name: "Imported records", preset: :vinyl, visibility: :public)
    export = StringIO.new("Artist,Title,Format,release_id\nExample Artist,Example Album,LP,#{RELEASE_ID}\n")
    DiscogsCollectionImport.new(@collection).import(export)
    @item = @collection.items.sole
    @cache_key = [ "discogs-thumbnail", RELEASE_ID ]
    Rails.cache.write(@cache_key, THUMBNAIL)
  end

  teardown do
    Rails.cache = @previous_cache
    ENV["DISCOGS_TOKEN"] = @previous_token
  end

  test "an already imported release shows a preview in the owner's views" do
    sign_in(@owner)
    get my_collection_path(@collection)
    assert_response :success
    assert_select '[data-controller="discogs-cover"] [data-discogs-cover-target="image"][hidden]'
    assert_select 'a[data-discogs-cover-target="attribution"][href=?][hidden]', "https://www.discogs.com/release/#{RELEASE_ID}"

    get collection_path(@collection.slug)
    assert_response :success
    assert_select "[data-discogs-cover-url-value=?]", preview_path

    get collection_item_path(@collection.slug, @item)
    assert_response :success
    assert_select "[data-discogs-cover-url-value=?]", preview_path

    get preview_path, as: :json
    assert_response :success
    assert_includes response.headers.fetch("Cache-Control"), "no-store"
    assert_equal({ "thumbnail_url" => THUMBNAIL }, response.parsed_body)
    assert_nil @item.reload.cover_art_mbid
    assert_not @item.public_cover_art?
  end

  test "a published collection's previews stay scoped to its owner" do
    get collection_path(@collection.slug)
    assert_response :success
    assert_select '[data-controller="discogs-cover"]', count: 0
    get preview_path
    assert_redirected_to new_session_path

    sign_in(CatalogAccount.create!(email: "preview-visitor@example.org", password: PASSWORD))
    get collection_item_path(@collection.slug, @item)
    assert_response :success
    assert_select '[data-controller="discogs-cover"]', count: 0
    get preview_path, as: :json
    assert_response :not_found
  end

  test "saved archive art takes precedence and keeps its own public setting" do
    @item.update!(cover_art_mbid: ARCHIVE_RELEASE)
    sign_in(@owner)

    get collection_path(@collection.slug)
    assert_select '[data-controller="discogs-cover"]', count: 0
    assert_select "img[src=?]", CoverArtArchive.image_url(ARCHIVE_RELEASE)
    get preview_path, as: :json
    assert_equal({ "thumbnail_url" => nil }, response.parsed_body)

    delete session_path
    get collection_path(@collection.slug)
    assert_select "img[src=?]", CoverArtArchive.image_url(ARCHIVE_RELEASE), count: 0
  end

  private

  def preview_path
    my_collection_item_discogs_cover_path(@collection, @item)
  end

  def sign_in(account)
    post session_path, params: { email: account.email, password: PASSWORD }
    assert_redirected_to my_collections_path
  end
end
