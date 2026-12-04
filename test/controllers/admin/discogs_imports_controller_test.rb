require "test_helper"
require "tempfile"

class Admin::DiscogsImportsControllerTest < ActionDispatch::IntegrationTest
  PASSWORD = "synthetic import test password".freeze
  CSV = <<~CSV.freeze
    Artist,Title,Format,release_id
    Sample Artist,Existing copy,CD,987650001
    Sample Artist,New copy,CD,987650002
    Sample Artist,Invalid ID,CD,not-an-id
  CSV

  setup do
    @admin = CatalogAccount.create!(email: "import-admin@example.org", password: PASSWORD)
    @music = Collection.create!(name: "Synthetic disc collection", visibility: :public, preset: :compact_disc)
  end

  test "only a signed-in administrator can open or submit a music collection import" do
    get collection_path(@music.slug)
    assert_select "a", text: "Import Discogs CSV", count: 0
    get new_admin_collection_discogs_import_path(@music)
    assert_redirected_to new_session_path
    post admin_collection_discogs_import_path(@music)
    assert_redirected_to new_session_path

    sign_in
    get collection_path(@music.slug)
    assert_select "a[href=?]", new_admin_collection_discogs_import_path(@music), text: "Import Discogs CSV"
    get admin_collection_path(@music)
    assert_select "a[href=?]", new_admin_collection_discogs_import_path(@music), text: "Import Discogs CSV"
    get new_admin_collection_discogs_import_path(@music)
    assert_response :success
    assert_select 'a[href="https://www.discogs.com/users/export"]'
    assert_select 'form[action=?][enctype="multipart/form-data"]', admin_collection_discogs_import_path(@music)
    assert_select 'input[type="file"][name="discogs_csv"][required]'
    assert_includes response.headers.fetch("Cache-Control"), "no-store"

    general = Collection.create!(name: "Synthetic object collection")
    get admin_collection_path(general)
    assert_select "a", text: "Import Discogs CSV", count: 0
    get new_admin_collection_discogs_import_path(general)
    assert_response :not_found
    post admin_collection_discogs_import_path(general)
    assert_response :not_found
  end

  test "reports import counts on the requested public collection without storing the upload" do
    sign_in
    @music.items.create!(title: "Existing local title", discogs_release_id: "987650001", format: "Album")
    other = Collection.create!(name: "Other disc collection", preset: :compact_disc)
    other.items.create!(title: "Other collection copy", discogs_release_id: "987650002", format: "Other CD")

    assert_no_difference("ActiveStorage::Blob.count") do
      upload(@music)
    end
    assert_response :see_other
    assert_redirected_to collection_path(@music.slug)
    follow_redirect!
    assert_includes response.body, "Discogs import complete. 1 added, 1 already in this collection, 1 skipped."
    assert_equal [ "Existing local title", "New copy" ], @music.items.order(:title).pluck(:title)
    assert_equal "Other collection copy", other.items.sole.title
  end

  test "private imports return to the admin collection" do
    sign_in
    @music.visibility_private!
    upload(@music)
    assert_response :see_other
    assert_redirected_to admin_collection_path(@music)
    assert_equal 2, @music.items.count
  end

  test "missing or invalid files render recoverable errors without creating items" do
    sign_in
    assert_no_difference("Item.count") do
      post admin_collection_discogs_import_path(@music), params: { discogs_csv: "not-an-upload" }
      assert_response :unprocessable_content
      assert_includes response.body, "Choose a Discogs collection CSV file."

      upload(@music, "private example text instead of a CSV export")
      assert_response :unprocessable_content
      assert_select '[role="alert"]'
      assert_not_includes response.body, "private example text"
    end
  end

  private

  def sign_in
    post session_path, params: { email: @admin.email, password: PASSWORD }
    assert_redirected_to admin_root_path
  end

  def upload(collection, contents = CSV)
    Tempfile.create("discogs-test-import", binmode: true) do |file|
      file.write(contents)
      file.flush
      csv = Rack::Test::UploadedFile.new(file.path, "text/csv", true, original_filename: "example-collection.csv")
      post admin_collection_discogs_import_path(collection), params: { discogs_csv: csv }
    end
  end
end
