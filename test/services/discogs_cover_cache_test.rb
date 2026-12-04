require "test_helper"

class DiscogsCoverCacheTest < ActiveSupport::TestCase
  THUMBNAIL_URL = "https://i.discogs.com/sample/rs:fit/g:sm/q:40/h:150/w:150/synthetic.jpeg"
  JPEG = "\xff\xd8\xffsynthetic-cover".b.freeze
  UPDATED_JPEG = "\xff\xd8\xffupdated-cover".b.freeze

  class TestCache < DiscogsCoverCache
    attr_reader :requests

    def initialize(*responses)
      super(cache: ActiveSupport::Cache::MemoryStore.new)
      @responses = responses
      @requests = []
    end

    private

    def request_thumbnail(request)
      @requests << request
      response = @responses.shift
      raise response if response.is_a?(Exception)

      yield response
    end
  end

  test "fetches binary artwork only from the Discogs CDN without credentials" do
    cache = TestCache.new(image_response)

    cover = cache.fetch(THUMBNAIL_URL)

    assert_equal JPEG, cover.body
    assert_equal Encoding::BINARY, cover.body.encoding
    assert_equal "image/jpeg", cover.content_type
    request = cache.requests.sole
    assert_equal THUMBNAIL_URL, request.uri.to_s
    assert_equal "GET", request.method
    assert_equal "identity", request["Accept-Encoding"]
    assert_nil request["Authorization"]
    assert_nil request["Cookie"]
  end

  test "caps the Discogs CDN freshness at six hours and replaces expired previews" do
    cache = TestCache.new(image_response(cache_control: "public, max-age=31536000", age: 10_000_000), image_response(chunks: [ UPDATED_JPEG ]))

    assert_equal JPEG, cache.fetch(THUMBNAIL_URL).body
    travel 6.hours - 1.minute do
      assert_equal JPEG, cache.fetch(THUMBNAIL_URL).body
      assert_equal 1, cache.requests.size
    end
    travel 6.hours + 1.minute do
      assert_equal UPDATED_JPEG, cache.fetch(THUMBNAIL_URL).body
      assert_equal 2, cache.requests.size
    end
  end

  test "honors shorter upstream cache freshness and serves no stale image on failure" do
    first = image_response(cache_control: "public, max-age=3600, s-maxage=600", age: 540)
    cache = TestCache.new(first, Net::ReadTimeout.new, image_response(chunks: [ UPDATED_JPEG ]))

    assert_equal JPEG, cache.fetch(THUMBNAIL_URL).body
    travel 30.seconds do
      assert_equal JPEG, cache.fetch(THUMBNAIL_URL).body
      assert_equal 1, cache.requests.size
    end
    travel 90.seconds do
      assert_nil cache.fetch(THUMBNAIL_URL)
      assert_equal UPDATED_JPEG, cache.fetch(THUMBNAIL_URL).body
      assert_equal 3, cache.requests.size
    end
  end

  test "does not cache upstream no-store responses" do
    cache = TestCache.new(image_response(cache_control: "no-store"), image_response(chunks: [ UPDATED_JPEG ]))

    assert_equal JPEG, cache.fetch(THUMBNAIL_URL).body
    assert_equal UPDATED_JPEG, cache.fetch(THUMBNAIL_URL).body
    assert_equal 2, cache.requests.size
  end

  test "rejects unsafe origins and paths before issuing an HTTP request" do
    cache = TestCache.new

    [ nil, "http://i.discogs.com/a.jpeg", "https://i.discogs.com.example.org/a.jpeg", "https://i.discogs.com:8443/a.jpeg",
      "https://user@i.discogs.com/a.jpeg", "https://i.discogs.com/a.jpeg?q=example", "https://i.discogs.com/a.jpeg#fragment",
      "https://i.discogs.com/a.svg", "//i.discogs.com/a.jpeg" ].each do |url|
      assert_nil cache.fetch(url)
    end
    assert_empty cache.requests
  end

  test "does not follow redirects or cache errors and rejects unsafe image bytes" do
    redirect = Net::HTTPFound.new("1.1", "302", "Found")
    redirect["Location"] = "https://example.org/redirected.jpeg"
    oversized = image_response(chunks: [ JPEG, "x" * DiscogsCoverCache::MAX_BYTES ])
    invalid_mime = image_response(content_type: "text/html")
    invalid_signature = image_response(chunks: [ "<svg></svg>" ])
    cache = TestCache.new(redirect, oversized, invalid_mime, invalid_signature, image_response)

    4.times { assert_nil cache.fetch(THUMBNAIL_URL) }
    assert_equal JPEG, cache.fetch(THUMBNAIL_URL).body
    assert_equal [ THUMBNAIL_URL ] * 5, cache.requests.map { |request| request.uri.to_s }
  end

  private

  def image_response(chunks: [ JPEG ], content_type: "image/jpeg", cache_control: nil, age: nil)
    response = Net::HTTPOK.new("1.1", "200", "OK")
    response["Content-Type"] = content_type
    response["Cache-Control"] = cache_control if cache_control
    response["Age"] = age.to_s if age
    response.define_singleton_method(:read_body) { |&receive| chunks.each(&receive) }
    response
  end
end
