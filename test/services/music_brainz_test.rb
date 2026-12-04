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

  test "searches physical music formats and normalizes releases for pressing review" do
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
    assert_includes limit["query"], 'format:"CD"'
    assert_includes limit["query"], 'format:"Cassette"'
    assert_not_includes limit["query"], 'format:"Digital Media"'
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
    query = URI.decode_www_form(provider.uri.query).to_h.fetch("query")
    assert query.start_with?('(barcode:"042526000010" OR barcode:"0042526000010") AND ')
    assert_includes query, 'format:"CD"'
    assert_includes query, 'format:"Cassette"'
  end

  test "keeps the known date precision and counts vinyl discs separately from bundled media" do
    vinyl = Collection.new(preset: :vinyl)
    release = {
      "id" => RELEASE_ID, "title" => "Sample double album", "date" => "1995-05",
      "media" => [ { "format" => '12" Vinyl' }, { "format" => '12" Vinyl' }, { "format" => "CD" } ],
      "disambiguation" => "Deluxe edition"
    }
    provider = provider_for("releases" => [ release ])

    result = provider.search(title: "Sample album", collection: vinyl).fetch(:releases).sole

    assert_equal [ "1995", "1995-05", "12″ Vinyl", "2", "Deluxe edition" ],
      result.values_at(:year, :date, :catalog_format, :disc_count, :disambiguation)
    assert_not result.key?(:playback_speed)
  end

  test "rejects empty and malformed lookup terms before contacting the provider" do
    provider = provider_for({})
    assert_raises(MusicBrainz::InvalidQuery) { provider.search(title: "  ") }
    assert_raises(MusicBrainz::InvalidQuery) { provider.search(barcode: "abc://12") }
    assert_raises(MusicBrainz::InvalidQuery) { provider.search(creator: "x" * 201) }
    assert_raises(MusicBrainz::InvalidQuery) { provider.search(title: "River", format: 'CD" OR *:*') }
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
    assert_includes query, 'format:"Vinyl"'
    assert_includes query, 'format:"CD"'
    assert_includes query, 'format:"Cassette"'
  end

  test "drops digital-only results and retains the physical format of a mixed release" do
    release = { "id" => RELEASE_ID, "title" => "A Passing Storm" }
    provider = provider_for("releases" => [
      release.merge("title" => "Download edition", "media" => [ { "format" => "Digital Media" } ]),
      release.merge("title" => "Disc edition", "media" => [ { "format" => "CD" }, { "format" => "Digital Media" } ]),
      release.merge("title" => "Tape edition", "media" => [ { "format" => "Cassette" } ])
    ])

    results = provider.search(barcode: "042526000010").fetch(:releases)
    assert_equal [ "Disc edition", "Tape edition" ], results.pluck(:title)
    assert_equal [ "CD", "Cassette" ], results.pluck(:format)
  end

  test "a chosen physical format narrows cover lookup while generic vinyl includes record sizes" do
    release = { "id" => RELEASE_ID, "title" => "A Passing Storm" }
    data = { "releases" => [
      release.merge("media" => [ { "format" => "CD" } ]),
      release.merge("media" => [ { "format" => '12" Vinyl' } ])
    ] }

    cd_provider = provider_for(data, "cd")
    assert_equal [ "CD" ], cd_provider.search_cover([ "A Passing Storm" ], format: "CD").fetch(:releases).pluck(:format)
    assert_not_includes URI.decode_www_form(cd_provider.uri.query).to_h.fetch("query"), 'format:"Cassette"'

    vinyl_provider = provider_for(data, "vinyl")
    assert_equal [ '12" Vinyl' ], vinyl_provider.search(title: "A Passing Storm", format: "Vinyl").fetch(:releases).pluck(:format)
    assert_includes URI.decode_www_form(vinyl_provider.uri.query).to_h.fetch("query"), 'format:"12\" Vinyl"'
  end

  test "vinyl cover searches use the selected size and normalize bundled formats" do
    collection = Collection.new(preset: :vinyl)
    provider = provider_for("releases" => [
      release("Disc", [ "CD" ]),
      release("LP", [ '12" Vinyl' ]),
      release("Single", [ '7" Vinyl', "Cassette" ]),
      release("Bundled records", [ '7" Vinyl', '12" Vinyl' ])
    ])

    releases = provider.search_cover([ "A Passing Storm" ], format: "7″ Vinyl", collection: collection).fetch(:releases)

    query = URI.decode_www_form(provider.uri.query).to_h.fetch("query")
    assert_includes query, 'format:"7\" Vinyl"'
    assert_not_includes query, 'format:"12\" Vinyl"'
    assert_not_includes query, 'format:"CD"'
    assert_equal [ "Single", "Bundled records" ], releases.pluck(:title)
    assert_equal [ "7″ Vinyl", "7″ Vinyl" ], releases.pluck(:catalog_format)
    assert_equal '7" Vinyl + Cassette', releases.first.fetch(:format)
  end

  test "compact disc searches use CD variants and map the release group types" do
    collection = Collection.new(preset: :compact_disc)
    provider = provider_for("releases" => [
      release("LP", [ '12" Vinyl' ]),
      release("Download", [ "Digital Media" ]),
      release("Disc", [ "CD-R", '12" Vinyl' ]).merge("release-group" => { "primary-type" => "EP" }),
      release("Anthology", [ "SHM-CD" ]).merge("release-group" => { "primary-type" => "Album", "secondary-types" => [ "Compilation" ] }),
      release("Unclassified disc", [ "CD" ])
    ])

    releases = provider.search(barcode: "042526000010", collection: collection).fetch(:releases)

    query = URI.decode_www_form(provider.uri.query).to_h.fetch("query")
    assert_includes query, 'format:"CD-R"'
    assert_includes query, 'format:"SHM-CD"'
    assert_not_includes query, 'format:"12\" Vinyl"'
    assert_not_includes query, 'format:"Digital Media"'
    assert_equal [ "Disc", "Anthology", "Unclassified disc" ], releases.pluck(:title)
    assert_equal [ "EP", "Compilation", "Other CD" ], releases.pluck(:catalog_format)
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

  test "matches Discogs by its canonical release URL and one live release relationship" do
    url = "https://www.discogs.com/release/9876543210"
    relation = discogs_relation(RELEASE_ID.upcase)
    provider = provider_for("resource" => url, "relations" => [
      relation, relation.merge("ended" => true), relation.merge("type" => "purchase for download")
    ])

    assert_equal RELEASE_ID, provider.release_id_for_discogs(discogs_id: "9876543210")
    assert_equal "https", provider.uri.scheme
    assert_equal "musicbrainz.org", provider.uri.host
    assert_equal "/ws/2/url", provider.uri.path
    assert_equal({ "resource" => url, "inc" => "release-rels", "fmt" => "json" }, URI.decode_www_form(provider.uri.query).to_h)
  end

  test "rejects unrelated, ambiguous, missing or invalid Discogs references" do
    url = "https://www.discogs.com/release/9876543210"
    relation = discogs_relation(RELEASE_ID)
    unrelated = provider_for({ "resource" => "#{url}1", "relations" => [ relation ] }, "unrelated")
    ambiguous = provider_for({ "resource" => url, "relations" => [ relation, discogs_relation("aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa") ] }, "ambiguous")
    missing = provider_for({ "resource" => url, "relations" => [ relation.merge("ended" => true) ] }, "missing")
    invalid = provider_for({}, "invalid")

    assert_nil unrelated.release_id_for_discogs(discogs_id: "9876543210")
    assert_nil ambiguous.release_id_for_discogs(discogs_id: "9876543210")
    assert_nil missing.release_id_for_discogs(discogs_id: "9876543210")
    assert_nil invalid.release_id_for_discogs(discogs_id: url)
    assert_nil invalid.uri
  end

  private
    def release(title, formats)
      { "id" => RELEASE_ID, "title" => title, "media" => formats.map { |format| { "format" => format } } }
    end

    def provider_for(response, lock = "rate-limit")
      TestProvider.new(response, lock_path: File.join(@directory, lock))
    end

    def discogs_relation(id)
      { "type" => "discogs", "ended" => false, "release" => { "id" => id } }
    end
end
