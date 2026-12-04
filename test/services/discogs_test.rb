require "test_helper"
require "tmpdir"

class DiscogsTest < ActiveSupport::TestCase
  class TestProvider < Discogs
    attr_reader :request

    def self.access_token
      "synthetic-test-token"
    end

    def initialize(response, lock_path:)
      super(lock_path:)
      @response = response
    end

    private
      def fetch(request)
        @request = request
        JSON.generate(@response) unless @response.nil?
      end
  end

  setup do
    @directory = Dir.mktmpdir("cabinet-discogs-test")
  end

  teardown do
    FileUtils.remove_entry(@directory)
  end

  test "builds an authenticated physical pressing search and returns only display fields" do
    thumbnail = "https://i.discogs.com/synthetic-signature/rs:fit/g:sm/q:40/h:150/w:150/sample.jpeg"
    release = {
      "id" => 810_724, "type" => "release", "title" => "River Glass - Wind & Wire", "year" => "1995",
      "format" => [ "Vinyl", '12"', "LP", "Reissue", "Clear" ], "label" => [ "Harbor Records" ], "catno" => "HR-19",
      "country" => "UK", "thumb" => thumbnail, "cover_image" => "https://i.discogs.com/full-size.jpeg",
      "uri" => "/release/810724-test", "community" => { "want" => 35 }
    }
    provider = provider_for({ "results" => [ release ], "pagination" => { "pages" => 3 } })

    result = provider.search(title: "Wind & Wire", creator: "River Glass", catalog_number: "HR-19", format: "12″ Vinyl")
    uri = provider.request.uri
    assert_equal "https", uri.scheme
    assert_equal "api.discogs.com", uri.host
    assert_equal "/database/search", uri.path
    assert_equal "Discogs token=synthetic-test-token", provider.request["Authorization"]
    assert_equal "CabinetCatalog/0.1", provider.request["User-Agent"]
    assert_equal "application/vnd.discogs.v2.plaintext+json", provider.request["Accept"]
    assert_equal({
      "release_title" => "Wind & Wire", "artist" => "River Glass", "catno" => "HR-19",
      "type" => "release", "format" => "Vinyl", "page" => "1", "per_page" => "25"
    }, URI.decode_www_form(uri.query).to_h)
    assert_equal({
      id: "810724", title: "Wind & Wire", creator: "River Glass", year: "1995", date: "1995", country: "UK",
      format: '12" Vinyl', disambiguation: "LP, Reissue, Clear", label: "Harbor Records",
      catalog_number: "HR-19", thumbnail_url: thumbnail, source_url: "https://www.discogs.com/release/810724"
    }, result.fetch(:releases).sole)
    assert result.fetch(:more)
    assert_equal 2, result.fetch(:next_page)
  end

  test "omits missing thumbnails and ignores unsafe or placeholder URLs" do
    urls = [
      nil, "", true, "https://st.discogs.com/images/spacer.gif", "https://i.discogs.com/spacer.gif",
      "https://i.discogs.com/placeholder.png", "https://i.discogs.com/%70laceholder.png",
      "https://i.discogs.com/%00cover.jpeg", "https://i.discogs.com/%FFcover.jpeg", "http://i.discogs.com/art.jpeg",
      "https://i.discogs.com.example.org/art.jpeg", "https://i.discogs.com:8443/art.jpeg",
      "https://user@i.discogs.com/art.jpeg", "https://i.discogs.com/art.jpeg?token=example",
      "https://i.discogs.com/art.jpeg#fragment", "https://i.discogs.com/art.svg", "//i.discogs.com/art.jpeg"
    ]
    rows = urls.map.with_index(1) do |url, id|
      release(id, [ "Vinyl" ]).merge("thumb" => url, "cover_image" => "https://i.discogs.com/full-size.jpeg")
    end
    provider = provider_for({ "results" => rows })

    releases = provider.search(title: "River Glass").fetch(:releases)

    assert_equal urls.size, releases.size
    assert releases.none? { |row| row.key?(:thumbnail_url) }
  end

  test "fetches the exact release and prefers its validated primary thumbnail" do
    primary = "https://i.discogs.com/primary.jpeg"
    provider = provider_for({ "id" => 810_724, "images" => [
      { "type" => "secondary", "uri150" => "https://i.discogs.com/secondary.jpeg" },
      { "type" => "primary", "uri150" => primary, "uri" => "https://i.discogs.com/full-size.jpeg" }
    ] })

    assert_equal primary, provider.release_thumbnail(release_id: "810724")
    assert_equal "GET", provider.request.method
    assert_equal "https", provider.request.uri.scheme
    assert_equal "api.discogs.com", provider.request.uri.host
    assert_equal "/releases/810724", provider.request.uri.path
    assert_nil provider.request.uri.query
    assert_equal "Discogs token=synthetic-test-token", provider.request["Authorization"]
  end

  test "uses the first suitable release thumbnail when the primary image is unusable" do
    secondary = "https://i.discogs.com/secondary.png"
    provider = provider_for({ "id" => 810_724, "images" => [
      "malformed", { "type" => "secondary", "uri150" => "https://example.org/unsafe.jpeg" },
      { "type" => "primary", "uri150" => "https://i.discogs.com/placeholder.png", "uri" => "https://i.discogs.com/full-size.jpeg" },
      { "type" => "secondary", "uri150" => secondary }, { "type" => "secondary", "uri150" => "https://i.discogs.com/tertiary.png" }
    ] })

    assert_equal secondary, provider.release_thumbnail(release_id: 810_724)
  end

  test "a missing release or thumbnail yields no preview" do
    assert_nil provider_for(nil).release_thumbnail(release_id: "810724")
    provider = provider_for({ "id" => 810_724, "images" => [ { "uri" => "https://i.discogs.com/full-size.jpeg" } ] }, "no-image")

    assert_nil provider.release_thumbnail(release_id: "810724")
  end

  test "rejects invalid release IDs before requesting a thumbnail" do
    provider = provider_for({})
    [ nil, "0001", "+1", "0", "-1", " 1", "1\n", "1/2", "1?token=example", "9" * 21 ].each do |release_id|
      assert_raises(Discogs::InvalidQuery) { provider.release_thumbnail(release_id: release_id) }
    end
    assert_nil provider.request
  end

  test "rejects a response for a different release" do
    provider = provider_for({ "id" => 810_725, "images" => [ { "type" => "primary", "uri150" => "https://i.discogs.com/other.png" } ] })

    assert_raises(Discogs::Unavailable) { provider.release_thumbnail(release_id: "810724") }
  end

  test "fetches a later page and retains every physical pressing on it" do
    rows = (1..Discogs::PAGE_SIZE).map do |id|
      { "id" => id, "type" => "release", "title" => "River Glass - Pressing #{id}", "format" => [ "Vinyl" ] }
    end
    provider = provider_for({ "results" => rows, "pagination" => { "pages" => 2 } })

    result = provider.search(creator: "River Glass", page: "2")
    assert_equal "2", URI.decode_www_form(provider.request.uri.query).to_h.fetch("page")
    assert_equal rows.pluck("id").map(&:to_s), result.fetch(:releases).pluck(:id)
    assert_not result.fetch(:more)
    assert_nil result.fetch(:next_page)
  end

  test "an empty eligible results page still allows advancing" do
    rows = [ { "id" => 30, "type" => "release", "title" => "River Glass - Download", "format" => [ "File" ] } ]
    provider = provider_for({ "results" => rows, "pagination" => { "pages" => 6 } })

    result = provider.search(title: "River Glass", page: 3)
    assert_empty result.fetch(:releases)
    assert result.fetch(:more)
    assert_equal 4, result.fetch(:next_page)
  end

  test "rejects invalid pages and stops at the configured page limit" do
    provider = provider_for({ "results" => [], "pagination" => { "pages" => 100 } })
    [ -1, 0, "now", 1.5, "1e1", "51", [] ].each do |page|
      assert_raises(Discogs::InvalidQuery) { provider.search(title: "River Glass", page: page) }
    end
    assert_nil provider.request

    result = provider.search(title: "River Glass", page: 50)
    assert_not result.fetch(:more)
    assert_nil result.fetch(:next_page)
  end

  test "filters digital releases, wrong vinyl sizes, and invalid IDs" do
    rows = [
      { "id" => 30, "type" => "release", "title" => "River Glass - Download", "format" => [ "File", "MP3" ] },
      { "id" => 31, "type" => "release", "title" => "River Glass - LP", "format" => [ "Vinyl", '12"' ] },
      { "id" => 32, "type" => "release", "title" => "River Glass - Single", "format" => [ "Vinyl", '7"' ] },
      { "id" => "../1", "type" => "release", "title" => "Invalid release", "format" => [ "Vinyl" ] }
    ]
    provider = provider_for({ "results" => rows })

    assert_equal [ "32" ], provider.search(title: "River Glass", format: "7″ Vinyl").fetch(:releases).pluck(:id)
  end

  test "vinyl collection searches exclude CDs and distinguish unmapped multi-size releases" do
    collection = Collection.new(preset: :vinyl)
    rows = [
      release(31, [ "CD", "Album" ]),
      release(32, [ "Vinyl", "LP", "Album" ]),
      release(33, [ "Vinyl", '7"', '12"', "LP" ]),
      release(34, [ "CD", "Vinyl", '10"', "EP" ])
    ]
    provider = provider_for({ "results" => rows })

    releases = provider.search(title: "River Glass", collection: collection).fetch(:releases)

    assert_equal "Vinyl", URI.decode_www_form(provider.request.uri.query).to_h.fetch("format")
    assert_equal %w[32 33 34], releases.pluck(:id)
    assert_equal [ "12″ Vinyl", nil, "10″ Vinyl" ], releases.pluck(:catalog_format)
    assert_equal '7" Vinyl + 12" Vinyl', releases.second.fetch(:format)
  end

  test "vinyl size lookup omits LPs without a matching size and leaves ambiguous vinyl open for review" do
    collection = Collection.new(preset: :vinyl)
    rows = [ release(32, [ "Vinyl", "LP" ]), release(33, [ "Vinyl", '7"', '12"', "LP" ]), release(34, [ "Vinyl" ]) ]
    provider = provider_for({ "results" => rows })

    releases = provider.search(title: "River Glass", format: "7″ Vinyl", collection: collection).fetch(:releases)

    assert_equal %w[33 34], releases.pluck(:id)
    assert_equal [ "7″ Vinyl", nil ], releases.pluck(:catalog_format)
  end

  test "compact disc lookup keeps pressed and recordable editions and maps the CD type" do
    collection = Collection.new(preset: :compact_disc)
    rows = [
      release(31, [ "Vinyl", "LP", "Album" ]),
      release(32, [ "CDr", "EP" ]),
      release(33, [ "CD", "Album", "Compilation" ]),
      release(34, [ "CD", "Cassette", "Box Set" ]),
      release(35, [ "SACD", "Hybrid" ])
    ]
    provider = provider_for({ "results" => rows, "pagination" => { "pages" => 3 } })

    result = provider.search(barcode: "042526000010", collection: collection, page: 2)
    releases = result.fetch(:releases)

    assert_not URI.decode_www_form(provider.request.uri.query).to_h.key?("format")
    assert_equal %w[32 33 34 35], releases.pluck(:id)
    assert_equal [ "CD-R", "CD", "CD + Cassette", "SACD" ], releases.pluck(:format)
    assert_equal [ "EP", "Compilation", "Box Set", "Other CD" ], releases.pluck(:catalog_format)
    assert_equal 3, result.fetch(:next_page)
  end

  test "an exact barcode takes priority and retains its leading zero" do
    provider = provider_for({ "results" => [] })
    assert_empty provider.search(title: "Ignored", barcode: "0 42526-00001 0").fetch(:releases)
    query = URI.decode_www_form(provider.request.uri.query).to_h
    assert_equal "042526000010", query.fetch("barcode")
    assert_not query.key?("release_title")
  end

  test "rejects invalid lookup terms before creating a request" do
    provider = provider_for({})
    assert_raises(Discogs::InvalidQuery) { provider.search(title: "  ") }
    assert_raises(Discogs::InvalidQuery) { provider.search(title: "x" * 201) }
    assert_raises(Discogs::InvalidQuery) { provider.search(barcode: "88foo99") }
    assert_raises(Discogs::InvalidQuery) { provider.search(creator: "River Glass", format: "File") }
    assert_nil provider.request
  end

  test "blank and example tokens do not configure Discogs" do
    previous = ENV["DISCOGS_TOKEN"]
    ENV.delete("DISCOGS_TOKEN")
    assert_not Discogs.configured?
    ENV["DISCOGS_TOKEN"] = "your_discogs_token_here"
    assert_not Discogs.configured?
    ENV["DISCOGS_TOKEN"] = "synthetic-test-token"
    assert Discogs.configured?
  ensure
    ENV["DISCOGS_TOKEN"] = previous
  end

  test "rejects another lookup immediately after one has started" do
    assert_empty provider_for({ "results" => [] }).search(title: "River Glass").fetch(:releases)
    provider = provider_for({ "results" => [] })
    assert_raises(Discogs::Busy) { provider.search(title: "River Glass") }
    assert_raises(Discogs::Busy) { provider.release_thumbnail(release_id: "810724") }
    assert_nil provider.request
  end

  private
    def release(id, tags)
      { "id" => id, "type" => "release", "title" => "River Glass - Pressing #{id}", "format" => tags }
    end

    def provider_for(response, lock = "rate-limit")
      TestProvider.new(response, lock_path: File.join(@directory, lock))
    end
end
