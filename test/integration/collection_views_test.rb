require "test_helper"

class CollectionViewsTest < ActionDispatch::IntegrationTest
  PASSWORD = "synthetic collection views password"

  setup do
    @owner = CatalogAccount.create!(email: "view-owner@example.org", password: PASSWORD)
    @collection = @owner.collections.create!(name: "Coastal Records", preset: :vinyl, visibility: :public)
  end

  test "grid is the default and list presents a record's main details compactly" do
    item = @collection.items.create!(title: "The Breakwater", creator: "River Glass", format: "7″ Vinyl", year: 1998)
    path = collection_path(@collection.slug)

    [ {}, { view: "unsupported" } ].each do |params|
      get path, params: params
      assert_response :success
      assert_current_view "Grid"
      assert_select ".item-grid .item-card h2", text: item.title
      assert_select ".collection-item-list", count: 0
      assert_select "nav.pagination", count: 0
    end

    get view_link("List")["href"]
    assert_response :success
    assert_current_view "List"
    assert_select ".item-grid", count: 0
    assert_select ".collection-item-list .collection-item-row", count: 1 do
      assert_select ".collection-item-thumbnail", count: 1
      assert_select "a[href=?]", collection_item_path(@collection.slug, item, view: "list"), text: item.title
    end
    assert_select ".collection-item-row", text: /River Glass/
    assert_select ".collection-item-row", text: /7″ Vinyl/
    assert_select ".collection-item-row", text: /1998/

    get collection_item_path(@collection.slug, item, view: "list")
    assert_response :success
    assert_select 'nav[aria-label="Breadcrumb"] a[href=?]', collection_path(@collection.slug, view: "list"), text: @collection.name
  end

  test "view links and pagination preserve the current search, filter and sort" do
    per_page = ItemListing::PAGE_SIZES.fetch("list").first
    records = Array.new(per_page + 1) do |index|
      @collection.items.create!(title: "Harbor series %02d" % index, format: "7″ Vinyl")
    end
    @collection.items.create!(title: "Harbor series wrong size", format: "12″ Vinyl")
    @collection.items.create!(title: "Unrelated title", format: "7″ Vinyl")
    filters = { "q" => "Harbor series", "format_filter" => "7″ Vinyl", "sort" => "title" }

    get collection_path(@collection.slug), params: filters.merge("view" => "list", "page" => "2")
    assert_response :success
    assert_select ".collection-item-list .collection-item-row", count: 1 do
      assert_select "a[href=?]", collection_item_path(@collection.slug, records.last, view: "list"), text: records.last.title
    end

    grid_per_page = ItemListing::PAGE_SIZES.fetch("grid").first.to_s
    assert_equal filters.merge("view" => "grid", "page" => "2", "per_page" => grid_per_page), link_query(view_link("Grid"))
    list_params = filters.merge("view" => "list", "per_page" => per_page.to_s)
    assert_equal list_params.merge("page" => "2"), link_query(view_link("List"))
    assert_select 'form.item-filters input[type="hidden"][name="view"][value="list"]', count: 1

    assert_select 'nav.pagination[aria-label="Pagination above results"]', count: 1
    assert_select 'nav.pagination[aria-label="Pagination below results"]', count: 1
    assert_select 'nav.pagination span[aria-current="page"]', text: "2", count: 2
    assert_select 'nav.pagination span[aria-disabled="true"][aria-label="Next page"]', count: 2
    assert_select 'nav.pagination span[aria-disabled="true"][aria-label="Last page"]', count: 2
    assert_select 'nav.pagination a[rel="next"]', count: 0

    previous_links = css_select('nav.pagination a[rel="prev"]')
    assert_equal [ list_params.merge("page" => "1") ] * 2, previous_links.map { |link| link_query(link) }
    get previous_links.first["href"]
    assert_response :success
    assert_current_view "List"
    assert_select ".collection-item-list .collection-item-row", count: per_page
    assert_select 'nav.pagination span[aria-current="page"]', text: "1", count: 2
    assert_select 'nav.pagination span[aria-disabled="true"][aria-label="First page"]', count: 2
    assert_select 'nav.pagination span[aria-disabled="true"][aria-label="Previous page"]', count: 2
    assert_select 'nav.pagination a[rel="prev"]', count: 0
    next_links = css_select('nav.pagination a[rel="next"]')
    assert_equal [ list_params.merge("page" => "2") ] * 2, next_links.map { |link| link_query(link) }
  end

  test "long public and managed lists link to adjacent and boundary pages with gaps" do
    per_page = ItemListing::PAGE_SIZES.fetch("list").first
    @collection.items.insert_all!(Array.new(per_page * 14) { |index| { title: "Harbor pressing #{index}" } })
    Collection.reset_counters(@collection.id, :items)

    sign_in(@owner)
    [ collection_path(@collection.slug), my_collection_path(@collection) ].each do |path|
      get path, params: { view: "list", per_page: per_page, page: "7" }
      assert_response :success
      assert_select 'nav.pagination span[aria-current="page"]', text: "7", count: 2
      assert_select 'nav.pagination .pagination-gap[aria-hidden="true"]', text: "…", count: 4
      assert_select 'nav.pagination a[aria-label="Page 2"]', count: 2
      assert_select 'nav.pagination a[aria-label="Page 6"]', count: 2
      assert_select 'nav.pagination a[aria-label="Page 8"]', count: 2
      assert_select 'nav.pagination a[aria-label="Page 10"]', count: 0
      { "First page" => "1", "Last page" => "14" }.each do |label, page|
        boundary_links = css_select("nav.pagination a[aria-label=\"#{label}\"]")
        assert_equal 2, boundary_links.size
        boundary_links.each do |link|
          assert_equal path, URI.parse(link["href"]).path
          assert_equal page, link_query(link)["page"]
        end
      end
    end
  end

  test "a list row enables an imported cover preview only for the collection owner" do
    previous_token = ENV["DISCOGS_TOKEN"]
    ENV["DISCOGS_TOKEN"] = "synthetic-collection-views-token"
    item = @collection.items.create!(title: "Sample pressing", discogs_release_id: "987651234")
    list_path = collection_path(@collection.slug, view: "list")
    preview_path = my_collection_item_discogs_cover_path(@collection, item)

    get list_path
    assert_response :success
    assert_select ".collection-item-list [data-discogs-cover-url-value]", count: 0

    visitor = CatalogAccount.create!(email: "view-visitor@example.org", password: PASSWORD)
    sign_in(visitor)
    get list_path
    assert_response :success
    assert_select ".collection-item-list [data-discogs-cover-url-value]", count: 0

    delete session_path
    sign_in(@owner)
    get list_path
    assert_response :success
    assert_includes response.headers.fetch("Cache-Control"), "no-store"
    assert_select ".collection-item-list [data-discogs-cover-url-value=?]", preview_path, count: 1
    assert_select '.collection-item-list img[data-discogs-cover-target="image"][hidden][referrerpolicy="no-referrer"]', count: 1
    assert_not_includes response.body, ENV.fetch("DISCOGS_TOKEN")
  ensure
    ENV["DISCOGS_TOKEN"] = previous_token
  end

  private

  def assert_current_view(label)
    assert_select 'nav.segmented-control[aria-label="Collection view"] a[aria-current="page"][aria-label=?]', label, count: 1 do
      assert_select 'svg[aria-hidden="true"]', count: 1
    end
    assert_empty view_link(label).text.strip
  end

  def view_link(label)
    css_select('nav[aria-label="Collection view"] a').find { |link| link["aria-label"] == label }
  end

  def link_query(link)
    URI.decode_www_form(URI.parse(link["href"]).query.to_s).to_h
  end

  def sign_in(account)
    post session_path, params: { email: account.email, password: PASSWORD }
    assert_redirected_to my_collections_path
  end
end
