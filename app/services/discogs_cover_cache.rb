require "net/http"
require "uri"

class DiscogsCoverCache
  Cover = Data.define(:body, :content_type)
  MAX_AGE = 6.hours.to_i
  MAX_BYTES = 128.kilobytes
  CACHE = ActiveSupport::Cache::MemoryStore.new(size: 8.megabytes)
  IMAGE_SIGNATURES = {
    "image/jpeg" => /\A\xff\xd8\xff/n,
    "image/png" => /\A\x89PNG\r\n\x1a\n/n,
    "image/webp" => /\ARIFF.{4}WEBP/mn
  }.freeze

  def self.cached_url(release_id)
    Rails.cache.read([ "discogs-thumbnail", release_id ])
  end

  def self.resolve_url(release_id)
    Rails.cache.fetch([ "discogs-thumbnail", release_id ], expires_in: MAX_AGE) do |_, options|
      url = Discogs.new.release_thumbnail(release_id: release_id)
      options.expires_in = 10.minutes unless url
      url
    end
  end

  def initialize(cache: CACHE)
    @cache = cache
  end

  def fetch(thumbnail_url)
    uri = approved_uri(thumbnail_url)
    return unless uri

    cached = @cache.read(thumbnail_url)
    return cached if cached

    cover, max_age = download(uri)
    @cache.write(thumbnail_url, cover, expires_in: max_age) if cover && max_age.positive?
    cover
  end

  private

  def approved_uri(value)
    return unless value.is_a?(String) && value.bytesize.between?(1, 2_048)

    uri = URI.parse(value)
    return unless uri.is_a?(URI::HTTPS) && uri.host == Discogs::THUMBNAIL_HOST && uri.port == 443
    return if uri.userinfo || uri.query || uri.fragment

    uri if uri.path.match?(/\.(?:jpe?g|png|webp)\z/i)
  rescue URI::InvalidURIError
    nil
  end

  def download(uri)
    request = Net::HTTP::Get.new(uri, "User-Agent" => Discogs::USER_AGENT,
      "Accept" => IMAGE_SIGNATURES.keys.join(", "), "Accept-Encoding" => "identity")
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 6
    request_thumbnail(request) do |response|
      return unless response.is_a?(Net::HTTPOK)
      return if response["Content-Encoding"].present? && response["Content-Encoding"] != "identity"

      content_type = response.content_type.to_s.downcase
      signature = IMAGE_SIGNATURES[content_type]
      return unless signature

      length = response.content_length
      return if length && !length.between?(1, MAX_BYTES)

      body = "".b
      response.read_body do |chunk|
        return if body.bytesize + chunk.bytesize > MAX_BYTES || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

        body << chunk.b
      end
      return if length && body.bytesize != length
      return unless signature.match?(body)

      return [ Cover.new(body: body.freeze, content_type: content_type), cache_age(response) ]
    end
  rescue IOError, SocketError, SystemCallError, Timeout::Error, Net::ProtocolError, Net::HTTPBadResponse,
         Net::HTTPHeaderSyntaxError, OpenSSL::SSL::SSLError
    nil
  end

  def request_thumbnail(request, &block)
    http = Net::HTTP.new(Discogs::THUMBNAIL_HOST, 443, nil)
    http.use_ssl = true
    http.open_timeout = 2
    http.read_timeout = 3
    http.write_timeout = 2
    http.max_retries = 0
    http.start { |client| client.request(request, &block) }
  end

  def cache_age(response)
    directives = response["Cache-Control"].to_s.split(",").to_h do |directive|
      key, value = directive.split("=", 2)
      [ key.to_s.strip.downcase, value&.strip&.delete('"') ]
    end
    return 0 if directives.keys.intersect?(%w[no-cache no-store private])

    max_age = directives["s-maxage"] || directives["max-age"]
    return MAX_AGE unless max_age

    freshness = Integer(max_age, exception: false)
    return 0 unless freshness

    (freshness - [ response["Age"].to_i, 0 ].max).clamp(0, MAX_AGE)
  end
end
