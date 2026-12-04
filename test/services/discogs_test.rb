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
        JSON.generate(@response)
      end
  end

  setup do
    @directory = Dir.mktmpdir("cabinet-discogs-test")
  end

  teardown do
    FileUtils.remove_entry(@directory)
  end

  test "builds an authenticated physical pressing search and returns only display fields" do
    release = {
      "id" => 810_724, "type" => "release", "title" => "River Glass - Wind & Wire", "year" => "1995",
      "format" => [ "Vinyl", '12"', "LP", "Reissue", "Clear" ], "label" => [ "Harbor Records" ], "catno" => "HR-19",
      "country" => "UK", "cover_image" => "https://example.org/test-art.webp",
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
      catalog_number: "HR-19", source_url: "https://www.discogs.com/release/810724"
    }, result.fetch(:releases).sole)
    assert result.fetch(:more)
    assert_equal 2, result.fetch(:next_page)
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
    assert_nil provider.request
  end

  private
    def provider_for(response)
      TestProvider.new(response, lock_path: File.join(@directory, "rate-limit"))
    end
end
