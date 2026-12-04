require "json"
require "net/http"
require "uri"

class MusicBrainz
  class InvalidQuery < StandardError; end
  class NotConfigured < StandardError; end
  class Busy < StandardError; end
  class Unavailable < StandardError; end

  BASE_URL = "https://musicbrainz.org"
  RELEASE_SEARCH_URL = "#{BASE_URL}/ws/2/release"
  RELEASE_ID = /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i
  OTHER_PHYSICAL_FORMATS = [
    '3" Vinyl', "Quad Vinyl", "Flexi-disc", '7" Flexi-disc', "VinylDisc", "VinylDisc (CD side)", "VinylDisc (Vinyl side)",
    "Phonograph record", "Edison Diamond Disc", "Pathé disc", '7" Shellac', '10" Shellac', '12" Shellac',
    "Acetate", '7" Acetate', '10" Acetate', '12" Acetate',
    "Wax Cylinder", "Microcassette", "DCC", "DAT", "HDCD", "HQCD", "Blu-spec CD", "SHM-CD", "DTS CD",
    "Mixed Mode CD", "Data CD", "Copy Control CD", "8cm CD", "8cm CD-R", "CD+G", "Minimax CD",
    "Hybrid SACD", "Hybrid SACD (CD layer)", "Hybrid SACD (SACD layer)", "SHM-SACD",
    "DualDisc", "DualDisc (CD side)", "DualDisc (DVD-Video side)", "DualDisc (DVD-Audio side)",
    "DVD", "DVD-Video", "DVD-Audio", "Blu-ray", "VCD", "LaserDisc", '12" LaserDisc', "VHS"
  ].freeze
  RESULT_LIMIT = 15
  RESPONSE_LIMIT = 256.kilobytes
  MINIMUM_INTERVAL = 1.05

  def initialize(lock_path: Rails.root.join("tmp/musicbrainz-rate-limit"))
    @lock_path = lock_path
  end

  def self.configured?
    contact.present?
  end

  def self.contact
    value = ENV["MUSICBRAINZ_CONTACT"].to_s.strip
    return unless value.match?(/\A[!-~]{3,255}\z/)
    return value if URI::MailTo::EMAIL_REGEXP.match?(value)

    uri = URI.parse(value)
    value if uri.is_a?(URI::HTTP) && uri.host.present? && uri.userinfo.nil?
  rescue URI::InvalidURIError
    nil
  end

  def search(title: nil, creator: nil, catalog_number: nil, barcode: nil, format: nil, collection: nil)
    search_releases(search_query(title:, creator:, catalog_number:, barcode:), format, collection)
  end

  def search_cover(phrases, format: nil, collection: nil)
    raise InvalidQuery, "No clear text was found. Try a closer photo or search by title or artist." if phrases.empty?

    clauses = phrases.map do |text|
      term = phrase(text)
      "(release:#{term}^2 OR artist:#{term})"
    end
    search_releases(clauses.join(" OR "), format, collection)
  end

  def tracklist(release_id:)
    raise InvalidQuery, "Choose a MusicBrainz release first." unless RELEASE_ID.match?(release_id.to_s)

    uri = URI("#{RELEASE_SEARCH_URL}/#{release_id}")
    uri.query = URI.encode_www_form(inc: "recordings", fmt: "json")
    response = request_json(uri)
    raise Unavailable unless response["id"].to_s.casecmp?(release_id)

    media = objects(response["media"])
    media.filter_map do |medium|
      tracks = objects(medium["tracks"]).filter_map do |track|
        title = string(track["title"])
        next unless title

        [ string(track["number"]), title ].compact.join(" ").squish
      end
      tracks.join("\n") if tracks.any?
    end.join("\n\n")
  end

  def release_id_for_discogs(discogs_id:)
    return unless Discogs::RELEASE_ID.match?(discogs_id.to_s)

    release_url = "#{Discogs::RELEASE_URL}/#{discogs_id}"
    uri = URI("#{BASE_URL}/ws/2/url")
    uri.query = URI.encode_www_form(resource: release_url, inc: "release-rels", fmt: "json")
    response = request_json(uri)
    return unless response["resource"] == release_url

    ids = objects(response["relations"]).filter_map do |relation|
      next unless relation["type"] == "discogs" && relation["ended"] == false && relation["release"].is_a?(Hash)

      id = relation["release"]["id"]
      id.downcase if id.is_a?(String) && RELEASE_ID.match?(id)
    end.uniq
    ids.first if ids.one?
  end

  private
    def search_releases(query, format_choice, collection)
      physical_formats = MusicFormat::MUSICBRAINZ_BY_CHOICE.values.flatten | OTHER_PHYSICAL_FORMATS
      formats = if format_choice.blank?
        physical_formats
      elsif format_choice == "Vinyl"
        MusicFormat::MUSICBRAINZ_BY_CHOICE.values_at(*MusicFormat::VINYL_CHOICES).flatten | [ '3" Vinyl', "Quad Vinyl" ]
      else
        MusicFormat::MUSICBRAINZ_BY_CHOICE.fetch(format_choice) do
          raise InvalidQuery, "Choose a listed physical format or search all formats."
        end
      end
      formats = formats.select { |format| collection.allows_music_format?(format) } if collection
      raise InvalidQuery, "Choose a physical format for this collection." if formats.empty?

      uri = URI(RELEASE_SEARCH_URL)
      format_query = formats.map { |format| "format:#{phrase(format)}" }.join(" OR ")
      uri.query = URI.encode_www_form(query: "(#{query}) AND (#{format_query})", fmt: "json", limit: RESULT_LIMIT)
      response = request_json(uri)
      releases = response["releases"]
      raise Unavailable unless releases.is_a?(Array)

      {
        releases: objects(releases).first(RESULT_LIMIT).filter_map do |release|
          release_result(release, physical_formats, formats, collection)
        end,
        more: response["count"].is_a?(Integer) && response["count"] > releases.size
      }
    end

    def request_json(uri)
      contact = self.class.contact
      raise NotConfigured unless contact

      response = JSON.parse(with_request_slot { fetch(uri, contact) })
      raise Unavailable unless response.is_a?(Hash)

      response
    rescue JSON::ParserError, IOError, SocketError, SystemCallError, Timeout::Error,
           Net::ProtocolError, OpenSSL::SSL::SSLError
      raise Unavailable
    end

    def search_query(title:, creator:, catalog_number:, barcode:)
      barcode = barcode.to_s.strip
      return barcode_query(barcode) if barcode.present?

      terms = { release: title, artist: creator, catno: catalog_number }.filter_map do |field, value|
        term = value.to_s.squish
        next if term.empty?
        raise InvalidQuery, "Enter no more than 200 characters in each lookup field." if term.length > 200

        "#{field}:#{phrase(term)}"
      end
      raise InvalidQuery, "Enter a title, artist, catalog number, or barcode to search." if terms.empty?

      terms.join(" AND ")
    end

    def barcode_query(barcode)
      digits = barcode.delete(" -")
      unless digits.match?(/\A[0-9]{5,18}\z/)
        raise InvalidQuery, "Enter a barcode with 5 to 18 digits."
      end

      variants = [ digits ]
      # The same UPC-A is sometimes cataloged as an EAN-13 with a leading zero.
      variants << "0#{digits}" if digits.length == 12
      variants << digits[1..] if digits.length == 13 && digits.start_with?("0")
      variants.map { |code| "barcode:#{phrase(code)}" }.join(" OR ")
    end

    def phrase(value)
      escaped = value.gsub(/["\\]/) { |character| "\\#{character}" }
      %("#{escaped}")
    end

    def with_request_slot
      # All Puma processes in the app container share this file. Leave it in place on unlock.
      File.open(@lock_path, File::RDWR | File::CREAT, 0o600) do |lock|
        raise Busy unless lock.flock(File::LOCK_EX | File::LOCK_NB)

        now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        elapsed = now - lock.read.to_f
        raise Busy if elapsed >= 0 && elapsed < MINIMUM_INTERVAL

        lock.rewind
        lock.truncate(0)
        lock.write(now.to_s)
        lock.flush
        yield
      end
    end

    def fetch(uri, contact)
      request = Net::HTTP::Get.new(uri, "User-Agent" => "CabinetCatalog/0.1 (#{contact})")
      http = Net::HTTP.new(uri.host, uri.port, nil)
      http.use_ssl = true
      http.open_timeout = 2
      http.read_timeout = 3
      http.write_timeout = 2
      http.max_retries = 0

      body = +""
      http.start do |client|
        client.request(request) do |result|
          raise Busy if result.is_a?(Net::HTTPTooManyRequests) || result.is_a?(Net::HTTPServiceUnavailable)
          raise Unavailable unless result.is_a?(Net::HTTPOK)

          result.read_body do |chunk|
            raise Unavailable if body.bytesize + chunk.bytesize > RESPONSE_LIMIT

            body << chunk
          end
        end
      end
      body
    end

    def release_result(release, physical_formats, formats, collection)
      id = release["id"]
      title = string(release["title"])
      return unless id.is_a?(String) && RELEASE_ID.match?(id) && title

      credits = objects(release["artist-credit"])
      labels = objects(release["label-info"])
      media_formats = objects(release["media"]).pluck("format")
      media = media_formats & physical_formats
      matches = media & formats
      return if matches.empty?

      date = ReleaseMetadata.date(release["date"])
      if collection
        group = release["release-group"]
        descriptions = []
        if group.is_a?(Hash)
          descriptions = [ group["primary-type"], *Array(group["secondary-types"]) ].grep(String)
        end
        catalog_formats = matches.filter_map { |format| collection.catalog_music_format(format, descriptions: descriptions) }.uniq
      end

      metadata = {
        id: id,
        title: title,
        creator: credits.map { |credit| "#{credit["name"]}#{credit["joinphrase"]}" }.join.strip.presence,
        year: date&.slice(/\A\d{4}/),
        date: date,
        format: media.join(" + "),
        catalog_format: (catalog_formats.first if catalog_formats&.one?),
        barcode: string(release["barcode"]),
        label: joined_values(labels.filter_map { |entry| entry["label"]["name"] if entry["label"].is_a?(Hash) }),
        catalog_number: joined_values(labels.pluck("catalog-number")),
        country: string(release["country"]),
        disambiguation: string(release["disambiguation"]),
        source_url: "#{BASE_URL}/release/#{id}"
      }.compact
      if collection&.vinyl? && media_formats.all?(&:present?)
        metadata[:disc_count] = media_formats.count { |format| collection.allows_music_format?(format) }.to_s
      end
      metadata
    end

    def joined_values(values)
      values.filter_map { |value| string(value) }.reject { |value| [ "[none]", "[no label]" ].include?(value) }
        .uniq.join(", ").presence
    end

    def objects(value)
      value.is_a?(Array) ? value.grep(Hash) : []
    end

    def string(value)
      value.strip.presence if value.is_a?(String)
    end
end
