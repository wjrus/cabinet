require "test_helper"
require "tempfile"

class AudioFilesTest < ActionDispatch::IntegrationTest
  FLAC_BYTES = ("fLaC".b + "\0" * 48).freeze
  MP3_BYTES = ("ID3\x03\0\0\0\0\0\0\xFF\xFB\x90\x64".b + "\0" * 32).freeze

  setup do
    @collection = Collection.create!(name: "Synthetic recordings", visibility: :public)
    @item = @collection.items.create!(title: "Sample release")
    @admin = CatalogAccount.create!(email: "audio-admin@example.org", password: "a synthetic audio test password")
  end

  test "uploads start private even when the submitted payload asks for publication" do
    sign_in
    audio_file = upload_audio(FLAC_BYTES, "private-original.flac", "text/plain", public_playback: true)

    assert_not audio_file.public_playback?
    assert_equal "audio/flac", audio_file.file.content_type
    assert_equal "Side A", audio_file.label

    get edit_admin_collection_item_path(@collection, @item)
    assert_response :ok
    assert_select "audio[src=?]", admin_collection_item_audio_file_path(@collection, @item, audio_file)

    get collection_item_path(@collection.slug, @item)
    assert_response :ok
    assert_select "audio", count: 0

    get audio_playback_path(audio_file)
    assert_response :not_found
    assert_includes response.headers["Cache-Control"], "no-store"

    get admin_collection_item_audio_file_path(@collection, @item, audio_file)
    assert_response :ok
    assert_equal FLAC_BYTES, response.body.b
    assert_includes response.headers["Cache-Control"], "no-store"

    get download_admin_collection_item_audio_file_path(@collection, @item, audio_file)
    assert_response :ok
    assert_match(/\Aattachment;.*private-original\.flac/, response.headers["Content-Disposition"])
    assert_equal FLAC_BYTES, response.body.b
  end

  test "public playback supports seeking and respects current publication settings" do
    sign_in
    audio_file = upload_audio(MP3_BYTES, "private-original.mp3", "audio/mpeg")
    patch admin_collection_item_audio_file_path(@collection, @item, audio_file), params: { audio_file: { public_playback: "1" } }
    assert_redirected_to edit_admin_collection_item_path(@collection, @item, anchor: "audio")
    delete session_path

    path = audio_playback_path(audio_file)
    get collection_item_path(@collection.slug, @item)
    assert_response :ok
    assert_select "audio[src=?]", path
    assert_not_includes response.body, "private-original.mp3"

    get path, headers: { "Range" => "bytes=2-10" }
    assert_response :partial_content
    assert_equal "bytes", response.headers["Accept-Ranges"]
    assert_equal "bytes 2-10/#{MP3_BYTES.bytesize}", response.headers["Content-Range"]
    assert_equal "9", response.headers["Content-Length"]
    assert_equal "audio/mpeg", response.media_type
    assert_nil response.headers["Content-Disposition"]
    assert_includes response.headers["Cache-Control"], "no-store"
    assert_equal MP3_BYTES.byteslice(2..10), response.body.b

    head path
    assert_response :ok
    assert_equal MP3_BYTES.bytesize.to_s, response.headers["Content-Length"]
    assert_empty response.body

    get path, headers: { "Range" => "bytes=1000000-" }
    assert_response :range_not_satisfiable
    assert_equal "bytes */#{MP3_BYTES.bytesize}", response.headers["Content-Range"]

    @collection.update!(visibility: :private)
    get path
    assert_response :not_found

    @collection.update!(visibility: :public)
    sign_in
    patch admin_collection_item_audio_file_path(@collection, @item, audio_file), params: { audio_file: { public_playback: "0" } }
    assert_redirected_to edit_admin_collection_item_path(@collection, @item, anchor: "audio")
    delete session_path
    get path
    assert_response :not_found
  end

  test "admin media access requires sign-in and the correct item" do
    sign_in
    audio_file = upload_audio(FLAC_BYTES, "original.flac", "audio/flac")
    other_item = @collection.items.create!(title: "Another release")

    get admin_collection_item_audio_file_path(@collection, other_item, audio_file)
    assert_response :not_found

    delete session_path
    get download_admin_collection_item_audio_file_path(@collection, @item, audio_file)
    assert_redirected_to new_session_path
  end

  test "removes a published file through the admin route" do
    sign_in
    audio_file = upload_audio(FLAC_BYTES, "original.flac", "audio/flac")
    audio_file.update!(public_playback: true)

    assert_difference -> { @item.audio_files.count }, -1 do
      delete admin_collection_item_audio_file_path(@collection, @item, audio_file)
    end
    assert_redirected_to edit_admin_collection_item_path(@collection, @item, anchor: "audio")

    get audio_playback_path(audio_file)
    assert_response :not_found
  end

  test "rejects a file with a falsely advertised format" do
    sign_in
    assert_no_difference -> { @item.audio_files.count } do
      with_upload("<script>unrelated content</script>", "fake.mp3", "audio/mpeg") do |upload|
        post admin_collection_item_audio_files_path(@collection, @item), params: { audio_file: { label: "Side A", file: upload } }
      end
    end
    assert_redirected_to edit_admin_collection_item_path(@collection, @item, anchor: "audio")
    assert_equal "File must be MP3 or FLAC", flash[:alert]
  end

  test "rejects an oversized file before reading its content" do
    Tempfile.create("catalog-audio", binmode: true) do |file|
      file.truncate(AudioFile::MAX_BYTES + 1)
      upload = ActionDispatch::Http::UploadedFile.new(tempfile: file, filename: "large.flac")
      audio_file = @item.audio_files.build(label: "Side A")

      assert_not audio_file.attach_upload(upload)
      assert_not audio_file.file.attached?
      assert_equal [ "must be nonempty and no larger than 100 MiB" ], audio_file.errors[:file]
    end
  end

  private

  def sign_in
    post session_path, params: { email: @admin.email, password: "a synthetic audio test password" }
    assert_redirected_to admin_root_path
  end

  def upload_audio(bytes, filename, declared_type, **attributes)
    assert_difference -> { @item.audio_files.count } do
      with_upload(bytes, filename, declared_type) do |upload|
        post admin_collection_item_audio_files_path(@collection, @item),
          params: { audio_file: { label: "Side A", file: upload, **attributes } }
      end
    end
    assert_redirected_to edit_admin_collection_item_path(@collection, @item, anchor: "audio")
    @item.audio_files.sole
  end

  def with_upload(bytes, filename, declared_type)
    Tempfile.create("catalog-audio", binmode: true) do |file|
      file.write(bytes)
      file.flush
      yield Rack::Test::UploadedFile.new(file.path, declared_type, true, original_filename: filename)
    end
  end
end
