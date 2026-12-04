require "test_helper"

class CollectionFormatOptionsTest < ActionView::TestCase
  include ApplicationHelper

  test "vinyl size options keep provider aliases" do
    html = collection_format_options(Collection.new(preset: :vinyl), "12″ Vinyl")
    options = Nokogiri::HTML.fragment(html)

    assert_equal MusicFormat::VINYL_SIZES.keys, options.css("option").map { |option| option["value"] }
    vinyl = options.at_css("option[selected]")
    assert_equal "12″ Vinyl", vinyl["value"]
    assert_equal [ '12" Vinyl' ], JSON.parse(vinyl["data-musicbrainz-formats"])
  end

  test "collection choices maintain order and preserve only exact standard aliases" do
    collection = Collection.new(format_choices: [ "DAT", "Cassette", "cd" ])
    html = collection_format_options(collection, MusicFormat::CUSTOM)
    options = Nokogiri::HTML.fragment(html).css("option")

    assert_equal [ "DAT", "Cassette", "cd", MusicFormat::CUSTOM ], options.map { |option| option["value"] }
    assert_nil options[0]["data-musicbrainz-formats"]
    assert_equal [ "Cassette" ], JSON.parse(options[1]["data-musicbrainz-formats"])
    assert_nil options[2]["data-musicbrainz-formats"]
    assert_equal "selected", options.last["selected"]
  end

  test "format choices remain enabled inside a closed disclosure" do
    collection = Collection.new(format_choices: [ "Hardcover", "Paperback" ])
    render partial: "catalog/collections/format_choices", locals: { collection: collection }

    assert_select "details[open]", count: 0
    assert_select "details summary", text: "Format choices (2)"
    assert_select 'details .format-choice-list input[type=text][name="collection[format_choices][]"]:not([disabled])',
      count: 2
    assert_select 'details input[type=hidden][name="collection[format_choices][]"]', count: 1
  end

  test "format choices expand when invalid" do
    collection = Collection.new
    collection.errors.add(:format_choices, :invalid)
    render partial: "catalog/collections/format_choices", locals: { collection: collection }

    assert_select "details[open]", count: 1
  end
end
