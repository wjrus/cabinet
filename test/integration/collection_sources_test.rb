require "test_helper"

class CollectionSourcesTest < ActionDispatch::IntegrationTest
  FIRST_RELEASE = "987651234000"
  SECOND_RELEASE = "987651234001"
  UNLISTED_RELEASE = "987651234002"
  ART_MBID = "b1111111-2222-4333-8444-555555555555"
  MUSICBRAINZ_URL = "https://musicbrainz.org/release/a1111111-2222-4333-8444-555555555555"
  PASSWORD = "synthetic collection sources password"

  setup do
    @owner = CatalogAccount.create!(email: "source-owner@example.org", password: PASSWORD)
    @collection = @owner.collections.create!(name: "Sample record collection", preset: :vinyl, visibility: :public)
  end

  test "grid and list results show one Discogs credit and disclose the other displayed releases" do
    @collection.items.create!(title: "Match A", discogs_release_id: FIRST_RELEASE)
    @collection.items.create!(title: "Match B", discogs_release_id: FIRST_RELEASE)
    @collection.items.create!(title: "Match C", discogs_release_id: SECOND_RELEASE)
    @collection.items.create!(title: "Unlisted", discogs_release_id: UNLISTED_RELEASE)
    params = { q: "Match", sort: "title" }

    [ [ "grid", ".item-grid" ], [ "list", ".collection-item-list" ] ].each do |view, results|
      get collection_path(@collection.slug), params: params.merge(view: view)
      assert_discogs_sources(results)
    end

    sign_in
    get my_collection_path(@collection), params: params
    assert_discogs_sources(".admin-item-list")
  end

  test "source and cover credits follow the references visible on the page" do
    @collection.items.create!(title: "Linked release", source_url: MUSICBRAINZ_URL)
    cover = @collection.items.create!(title: "Release with saved art", cover_art_mbid: ART_MBID)
    @collection.items.create!(title: "Lookalike", source_url: "https://musicbrainz.org.example.org/")

    get collection_path(@collection.slug)
    assert_response :success
    assert_select ".collection-sources a[href=?]", MUSICBRAINZ_URL, text: "MusicBrainz"
    assert_select ".collection-sources a", text: "Cover Art Archive", count: 0
    assert_not_includes response.body, ART_MBID

    get collection_path(@collection.slug), params: { q: "Lookalike" }
    assert_response :success
    assert_select ".collection-sources", count: 0

    sign_in
    get my_collection_path(@collection)
    assert_response :success
    assert_select ".collection-sources a", text: "Cover Art Archive"

    delete session_path
    cover.update!(public_cover_art: true)
    get collection_path(@collection.slug, view: "list")
    assert_response :success
    assert_select ".collection-sources a", text: "Cover Art Archive"

    png = Vips::Image.black(10, 10).write_to_buffer(".png")
    cover.cover.attach(io: StringIO.new(png), filename: "cover.png", content_type: "image/png")
    get collection_path(@collection.slug)
    assert_response :success
    assert_select ".collection-sources a", text: "Cover Art Archive", count: 0
  ensure
    cover&.cover&.purge
  end

  private

  def assert_discogs_sources(results)
    assert_response :success
    assert_select "#{results} + footer.collection-sources", count: 1 do
      assert_select "a[href=?]", "#{Discogs::RELEASE_URL}/#{FIRST_RELEASE}", text: "Data provided by Discogs"
      assert_select "details:not([open]) > summary", text: "Release links"
      assert_select "details a[href=?]", "#{Discogs::RELEASE_URL}/#{SECOND_RELEASE}", text: "Match C"
      assert_select "details a", count: 1
    end
    assert_select "a", text: "Data provided by Discogs", count: 1
    assert_select "a[href=?]", "#{Discogs::RELEASE_URL}/#{UNLISTED_RELEASE}", count: 0
  end

  def sign_in
    post session_path, params: { email: @owner.email, password: PASSWORD }
    assert_redirected_to my_collections_path
  end
end
