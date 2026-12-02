require "test_helper"

class CollectionFormatOptionsTest < ActionView::TestCase
  include ApplicationHelper

  test "standard music options retain groups and provider aliases" do
    html = collection_format_options(MusicFormat::MUSICBRAINZ_BY_CHOICE.keys, "12″ Vinyl")
    options = Nokogiri::HTML.fragment(html)

    assert_equal MusicFormat::GROUPS.keys, options.css("optgroup").map { |group| group["label"] }
    vinyl = options.at_css("option[selected]")
    assert_equal "12″ Vinyl", vinyl["value"]
    assert_equal [ '12" Vinyl' ], JSON.parse(vinyl["data-musicbrainz-formats"])
    assert_equal "true", vinyl["data-vinyl-sleeve"]
  end

  test "collection choices maintain order and preserve only exact standard aliases" do
    html = collection_format_options([ "DAT", "Cassette", "cd" ], MusicFormat::CUSTOM)
    options = Nokogiri::HTML.fragment(html).css("option")

    assert_equal [ "DAT", "Cassette", "cd", MusicFormat::CUSTOM ], options.map { |option| option["value"] }
    assert_nil options[0]["data-musicbrainz-formats"]
    assert_equal [ "Cassette" ], JSON.parse(options[1]["data-musicbrainz-formats"])
    assert_nil options[2]["data-musicbrainz-formats"]
    assert_equal "selected", options.last["selected"]
  end

  test "format choices remain enabled inside a closed disclosure" do
    collection = Collection.new(preset: :music)
    render partial: "admin/collections/format_choices", locals: { collection: collection }

    assert_select "details[open]", count: 0
    assert_select "details summary", text: "Format choices (#{MusicFormat::MUSICBRAINZ_BY_CHOICE.size})"
    assert_select 'details .format-choice-list input[type=text][name="collection[format_choices][]"]:not([disabled])',
      count: MusicFormat::MUSICBRAINZ_BY_CHOICE.size
    assert_select 'details input[type=hidden][name="collection[format_choices][]"]', count: 1
  end

  test "format choices expand when invalid" do
    collection = Collection.new
    collection.errors.add(:format_choices, :invalid)
    render partial: "admin/collections/format_choices", locals: { collection: collection }

    assert_select "details[open]", count: 1
  end
end
