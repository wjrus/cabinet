require "json"
require "net/http"
require "timeout"
require "uri"

class CoverArtArchive
  BASE_URL = "https://coverartarchive.org/release"
  RESPONSE_LIMIT = 128.kilobytes
  MAX_REDIRECTS = 2
  TIMEOUT = 6

  def initialize(music_brainz: MusicBrainz.new)
    @music_brainz = music_brainz
  end

  def resolve(musicbrainz_id: nil, discogs_id: nil)
    id = musicbrainz_id.to_s.downcase unless musicbrainz_id.nil?
    return if id && !MusicBrainz::RELEASE_ID.match?(id)

    unless discogs_id.nil?
      return unless Discogs::RELEASE_ID.match?(discogs_id.to_s)

      linked_id = @music_brainz.release_id_for_discogs(discogs_id:)
      return unless linked_id && (id.nil? || id == linked_id)

      id = linked_id
    end

    return unless id && MusicBrainz::RELEASE_ID.match?(id)

    id if approved_front?(id)
  rescue MusicBrainz::NotConfigured, MusicBrainz::Busy, MusicBrainz::Unavailable
    nil
  end

  def self.image_url(mbid)
    id = mbid.to_s.downcase
    "#{BASE_URL}/#{id}/front-250" if MusicBrainz::RELEASE_ID.match?(id)
  end

  private
    def approved_front?(id)
      listing = listing_for(id)
      return false unless listing.is_a?(Hash) && listing["images"].is_a?(Array)
      return false unless %W[http://musicbrainz.org/release/#{id} https://musicbrainz.org/release/#{id}].include?(listing["release"])

      # The canonical thumbnail URL uses the first front image in the release listing.
      front = listing["images"].grep(Hash).find { |image| image["front"] == true }
      return false unless front && front["approved"] == true && front["thumbnails"].is_a?(Hash)

      thumbnail = front["thumbnails"]["250"]
      thumbnail.is_a?(String) && thumbnail.present?
    end

    def listing_for(id)
      uri = URI("#{BASE_URL}/#{id}")
      Timeout.timeout(TIMEOUT) do
        (MAX_REDIRECTS + 1).times do
          location, body = fetch(uri)
          return JSON.parse(body) if body

          uri = archive_redirect(location, id)
          break unless uri
        end
      end
      nil
    rescue JSON::ParserError, IOError, SocketError, SystemCallError, Timeout::Error,
           Net::ProtocolError, OpenSSL::SSL::SSLError
      nil
    end

    def archive_redirect(location, id)
      return unless location.is_a?(String)

      uri = URI.parse(location)
      return unless uri.is_a?(URI::HTTPS) && uri.port == 443 && uri.userinfo.nil? && uri.query.nil? && uri.fragment.nil?

      if uri.host == "archive.org"
        uri if uri.path == "/download/mbid-#{id}/index.json"
      elsif uri.host&.end_with?(".archive.org")
        uri if uri.path.match?(%r{\A/[0-9]+/items/mbid-#{Regexp.escape(id)}/index\.json\z})
      end
    rescue URI::InvalidURIError
      nil
    end

    def fetch(uri)
      request = Net::HTTP::Get.new(uri, "Accept" => "application/json", "User-Agent" => "CabinetCatalog/0.1")
      http = Net::HTTP.new(uri.host, uri.port, nil)
      http.use_ssl = true
      http.open_timeout = 2
      http.read_timeout = 2
      http.write_timeout = 2
      http.max_retries = 0

      body = +""
      http.start do |client|
        client.request(request) do |response|
          return [ response["location"], nil ] if response.is_a?(Net::HTTPRedirection)
          return unless response.is_a?(Net::HTTPOK) && response.content_type == "application/json"

          response.read_body do |chunk|
            return if body.bytesize + chunk.bytesize > RESPONSE_LIMIT

            body << chunk
          end
        end
      end
      [ nil, body ]
    end
end
