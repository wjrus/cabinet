require "test_helper"
require "tmpdir"

class MusicBrainzTest < ActiveSupport::TestCase
  RELEASE_ID = "68c74fe1-51f9-4aa2-9d98-ac827825f04e"

  class TestProvider < MusicBrainz
    attr_reader :uri

    def self.contact
      "catalog@example.org"
    end

    def initialize(response, lock_path:)
      super(lock_path: lock_path)
      @response = response
    end

    private
      def fetch(uri, _contact)
        @uri = uri
        JSON.generate(@response)
      end
  end

  setup do
    @directory = Dir.mktmpdir("cabinet-lookup-test")
  end

  teardown do
    FileUtils.remove_entry(@directory)
  end

  test "builds a vinyl query and normalizes release data for pressing review" do
    release = {
      "id" => RELEASE_ID, "title" => "A Passing Storm", "date" => "1995-05-12",
      "artist-credit" => [ { "name" => "River Glass", "joinphrase" => " & " }, { "name" => "An Unlit Room" } ],
      "label-info" => [ { "catalog-number" => "R-1995", "label" => { "name" => "Some Record Label" } } ],
      "country" => "GB", "media" => [ { "format" => '12" Vinyl' } ]
    }
    provider = provider_for("count" => 2, "releases" => [ release ])

    result = provider.search(title: 'Storm" OR *:*', creator: "River Glass", catalog_number: "R-1995")
    limit = URI.decode_www_form(provider.uri.query).to_h
    assert_equal "musicbrainz.org", provider.uri.host
    assert_equal "/ws/2/release", provider.uri.path
    assert_equal "15", limit["limit"]
    assert_includes limit["query"], 'release:"Storm\" OR *:*"'
    assert_includes limit["query"], 'artist:"River Glass"'
    assert_includes limit["query"], 'catno:"R-1995"'
    assert_includes limit["query"], 'format:"12\" Vinyl"'
    assert_equal({
      id: RELEASE_ID, title: "A Passing Storm", creator: "River Glass & An Unlit Room", year: "1995",
      date: "1995-05-12", format: '12" Vinyl', label: "Some Record Label", catalog_number: "R-1995",
      country: "GB", source_url: "https://musicbrainz.org/release/#{RELEASE_ID}"
    }, result.fetch(:releases).sole)
    assert result.fetch(:more)
  end

  test "an exact barcode takes priority and searches leading-zero equivalents" do
    provider = provider_for("releases" => [])
    assert_empty provider.search(title: "Omitted", barcode: "0 42526-00001 0").fetch(:releases)
    assert_equal '(barcode:"042526000010" OR barcode:"0042526000010")', URI.decode_www_form(provider.uri.query).to_h.fetch("query")
  end

  test "rejects empty and malformed lookup terms before contacting the provider" do
    provider = provider_for({})
    assert_raises(MusicBrainz::InvalidQuery) { provider.search(title: "  ") }
    assert_raises(MusicBrainz::InvalidQuery) { provider.search(barcode: "abc://12") }
    assert_raises(MusicBrainz::InvalidQuery) { provider.search(creator: "x" * 201) }
    assert_raises(MusicBrainz::InvalidQuery) { provider.tracklist(release_id: "../release") }
    assert_raises(MusicBrainz::InvalidQuery) { provider.search_cover([]) }
    assert_nil provider.uri
  end

  test "searches cover phrases as either title or artist and safely quotes recognized text" do
    provider = provider_for("releases" => [])
    assert_empty provider.search_cover([ "River Glass", 'Horizon" OR *:*' ]).fetch(:releases)

    query = URI.decode_www_form(provider.uri.query).to_h.fetch("query")
    assert_includes query, '(release:"River Glass"^2 OR artist:"River Glass")'
    assert_includes query, '(release:"Horizon\" OR *:*"^2 OR artist:"Horizon\" OR *:*")'
    assert_includes query, 'AND (format:"Vinyl"'
  end

  test "queries the selected pressing and preserves track order and numbering" do
    provider = provider_for(
      "id" => RELEASE_ID,
      "media" => [
        { "tracks" => [ { "number" => "A1", "title" => "Moonless Sky" }, { "number" => "B1", "title" => "Second Hand" } ] },
        { "tracks" => [ { "number" => "C", "title" => "The Clearing" } ] }
      ]
    )

    assert_equal "A1 Moonless Sky\nB1 Second Hand\n\nC The Clearing", provider.tracklist(release_id: RELEASE_ID)
    assert_equal "/ws/2/release/#{RELEASE_ID}", provider.uri.path
    assert_equal "recordings", URI.decode_www_form(provider.uri.query).to_h.fetch("inc")
  end

  test "rejects another request immediately after one has started" do
    assert_empty provider_for("releases" => []).search(title: "Valid").fetch(:releases)
    duplicate = provider_for("releases" => [])
    assert_raises(MusicBrainz::Busy) { duplicate.search(title: "Valid") }
    assert_nil duplicate.uri
  end

  private
    def provider_for(response)
      TestProvider.new(response, lock_path: File.join(@directory, "rate-limit"))
    end
end
