require "test_helper"

class PublicBrowseTest < ActionDispatch::IntegrationTest
  test "browse uses published front covers and bounds artwork shown in the masthead" do
    public_collection = Collection.create!(name: "Sample sleeves", visibility: :public)
    private_collection = Collection.create!(name: "Private sample sleeves", visibility: :private)
    covers = %w[A B C D].map { |suffix| attach_cover(public_collection, "Sample entry #{suffix}") }
    hidden = attach_cover(private_collection, "Private entry")

    get root_path
    assert_response :success
    assert_select ".browse-montage img", count: 3
    assert_select ".browse-collection-card", count: 1
    assert_select ".browse-collection-art img[src=?]", cover_asset_path(covers.first, size: :thumb)
    assert_select "img[src=?]", cover_asset_path(covers.last, size: :thumb), count: 0
    assert_select "img[src=?]", cover_asset_path(hidden, size: :thumb), count: 0
  end

  test "collections without photos retain their browse links" do
    collection = Collection.create!(name: "Sample postcards", visibility: :public)

    get root_path
    assert_response :success
    assert_select ".browse-montage-empty img", count: 0
    assert_select ".browse-collection-art-empty"
    assert_select ".browse-collection-card h2 a[href=?]", collection_path(collection.slug), text: collection.name
  end

  private
    def attach_cover(collection, title)
      item = collection.items.create!(title: title)
      image = Vips::Image.black(12, 12).write_to_buffer(".webp")
      item.cover.attach(io: StringIO.new(image), filename: "sample-cover.webp", content_type: "image/webp", identify: false)
      item
    end
end
