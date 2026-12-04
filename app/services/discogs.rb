require "json"
require "net/http"
require "uri"

class Discogs
  class InvalidQuery < StandardError; end
  class NotConfigured < StandardError; end
  class Busy < StandardError; end
  class Unavailable < StandardError; end

  API_URL = "https://api.discogs.com"
  SEARCH_URL = "#{API_URL}/database/search"
  RELEASE_URL = "https://www.discogs.com/release"
  THUMBNAIL_HOST = "i.discogs.com"
  USER_AGENT = "CabinetCatalog/0.1"
  MEDIA_TYPE = "application/vnd.discogs.v2.plaintext+json"
  RELEASE_ID = /\A[1-9][0-9]{0,19}\z/
  BARCODE = /\A[0-9]{5,18}\z/
  PAGE_SIZE = 25
  MAX_PAGE = 50
  RESPONSE_LIMIT = 256.kilobytes
  MINIMUM_INTERVAL = 1.05
  FORMAT_FILTERS = {
    "78 RPM Shellac" => "Shellac", "CD" => "CD", "CD-R" => "CDr", "SACD" => "SACD", "MiniDisc" => "Minidisc",
    "Cassette" => "Cassette", "8-track" => "8-Track Cartridge", "Reel-to-reel" => "Reel-To-Reel"
  }.freeze
  VINYL_SIZES = { "7″ Vinyl" => '7"', "10″ Vinyl" => '10"', "12″ Vinyl" => '12"' }.freeze
  PHYSICAL_FORMATS = (
    FORMAT_FILTERS.values | MusicFormat::COMPACT_DISC_MEDIA | [
      "Vinyl", "Acetate", "Flexi-disc", "Lathe Cut", "Cylinder", "DAT", "DCC", "DVD", "DVDr",
      "Laserdisc", "HD DVD", "Blu-ray", "Blu-ray-R", "VHS", "Betamax"
    ]
  ).map(&:downcase).freeze
  PACKAGE_FORMATS = [ "all media", "box set" ].freeze
  EDITION_TAGS = [
    "anniversary edition", "club edition", "deluxe edition", "limited edition", "numbered", "picture disc",
    "promo", "reissue", "remastered", "repress", "special edition", "test pressing", "white label",
    "mispress", "misprint", "partially unofficial", "unofficial release"
  ].freeze
  PLAYBACK_SPEEDS = {
    /\A16(?:[ -]*(?:⅔|2\/3))?\s*rpm\z/i => "16⅔",
    /\A33(?:[ -]*(?:⅓|1\/3))?\s*rpm\z/i => "33⅓",
    /\A45\s*rpm\z/i => "45",
    /\A78\s*rpm\z/i => "78"
  }.freeze

  def self.configured?
    access_token.present?
  end

  def self.access_token
    token = ENV["DISCOGS_TOKEN"].to_s.strip
    return if token == "your_discogs_token_here"

    token if token.match?(/\A[A-Za-z0-9_-]{1,256}\z/)
  end

  def initialize(lock_path: Rails.root.join("tmp/discogs-rate-limit"))
    @lock_path = lock_path
  end

  def search(title: nil, creator: nil, catalog_number: nil, barcode: nil, format: nil, page: 1, collection: nil)
    page = search_page(page)
    fields = search_fields(title:, creator:, catalog_number:, barcode:)
    provider_format = format_filter(format, collection)
    fields[:format] = provider_format if provider_format
    uri = URI(SEARCH_URL)
    uri.query = URI.encode_www_form(fields.merge(type: "release", page: page, per_page: PAGE_SIZE))

    response = request_json(uri)
    rows = response&.fetch("results", nil)
    raise Unavailable unless rows.is_a?(Array)

    releases = rows.first(PAGE_SIZE).grep(Hash).filter_map do |row|
      release_result(row, provider_format, format, collection)
    end
    pages = response["pagination"]["pages"] if response["pagination"].is_a?(Hash)
    next_page = page + 1 if pages.is_a?(Integer) && page < pages && page < MAX_PAGE
    { releases: releases, more: next_page.present?, next_page: next_page }
  end

  def release_thumbnail(release_id:)
    response = fetch_release(release_id)
    return unless response

    images = response["images"]
    return unless images.is_a?(Array)

    first_thumbnail = nil
    images.each do |image|
      next unless image.is_a?(Hash)

      url = thumbnail_url(image["uri150"])
      next unless url
      return url if image["type"] == "primary"

      first_thumbnail ||= url
    end
    first_thumbnail
  end

  def release_details(release_id:, collection: nil)
    release = fetch_release(release_id)
    return unless release

    title = detail_text(release["title"], limit: 240)
    raise Unavailable unless title

    id = release_id.to_s
    date = ReleaseMetadata.date(release["released"]) || ReleaseMetadata.date(release["year"])
    formats = release_formats(release["formats"])
    vinyl = formats.select { |format| format[:name].casecmp?("Vinyl") }
    if collection&.vinyl? && vinyl.empty? && declared_medium?(release["formats"])
      raise InvalidQuery, "Choose a Discogs release that includes vinyl."
    end

    sizes = vinyl.map { |format| MusicFormat.vinyl_size(format[:name], format[:descriptions]) }.uniq
    labels = objects(release["labels"])
    {
      id: id,
      title: title,
      creator: artist_credit(release["artists"]),
      year: date&.first(4),
      date: date,
      country: detail_text(release["country"]),
      format: joined_detail(formats.map { |format| format_description(format) }, separator: " + "),
      catalog_format: (sizes.first if sizes.size == 1),
      disc_count: disc_count(vinyl),
      playback_speed: playback_speed(vinyl),
      edition: edition_description(formats),
      genres: joined_detail(detail_strings(release["genres"])),
      styles: joined_detail(detail_strings(release["styles"])),
      label: joined_detail(label_values(labels, "name")),
      catalog_number: joined_detail(label_values(labels, "catno")),
      barcode: release_barcode(release["identifiers"]),
      tracklist: tracklist(release["tracklist"]),
      source_url: "#{RELEASE_URL}/#{id}"
    }.compact
  end

  private
    def fetch_release(release_id)
      id = release_id.to_s
      raise InvalidQuery, "Choose a valid Discogs release ID." unless RELEASE_ID.match?(id)

      response = request_json(URI("#{API_URL}/releases/#{id}"))
      return unless response

      raise Unavailable unless response["id"].to_s == id

      response
    end

    def search_page(page)
      number = case page
      when Integer then page
      when /\A[1-9][0-9]?\z/ then page.to_i
      end
      raise InvalidQuery, "Choose a Discogs results page from 1 to #{MAX_PAGE}." unless number&.between?(1, MAX_PAGE)

      number
    end

    def search_fields(title:, creator:, catalog_number:, barcode:)
      if barcode.present?
        digits = barcode.to_s.gsub(/[[:space:]-]+/, "")
        raise InvalidQuery, "Enter a barcode with 5 to 18 digits." unless BARCODE.match?(digits)

        return { barcode: digits }
      end

      fields = { release_title: title, artist: creator, catno: catalog_number }.transform_values { |value| value.to_s.squish }.compact_blank
      raise InvalidQuery, "Enter a title, artist, catalog number, or barcode to search." if fields.empty?
      raise InvalidQuery, "Enter no more than 200 characters in each lookup field." if fields.values.any? { |value| value.length > 200 }

      fields
    end

    def format_filter(format, collection)
      # Discogs accepts one format. Filter CDs and CDrs together when normalizing results.
      return "Vinyl" if format.blank? && collection&.vinyl?
      return if format.blank?

      if collection && !collection.allows_music_format?(format)
        raise InvalidQuery, "Choose a physical format for this collection."
      end
      return "Vinyl" if MusicFormat.vinyl_sleeve?(format)

      FORMAT_FILTERS.fetch(format) { raise InvalidQuery, "Choose a listed physical format or search all formats." }
    end

    def request_json(uri)
      token = self.class.access_token
      raise NotConfigured unless token

      request = Net::HTTP::Get.new(uri, "Authorization" => "Discogs token=#{token}", "User-Agent" => USER_AGENT, "Accept" => MEDIA_TYPE)
      body = with_request_slot { fetch(request) }
      return if body.nil?

      response = JSON.parse(body)
      raise Unavailable unless response.is_a?(Hash)

      response
    rescue JSON::ParserError, IOError, SocketError, SystemCallError, Timeout::Error,
           Net::ProtocolError, OpenSSL::SSL::SSLError
      raise Unavailable
    end

    def with_request_slot
      # Puma processes share this timestamp and advisory lock within the app container.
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

    def fetch(request)
      uri = request.uri
      http = Net::HTTP.new(uri.host, uri.port, nil)
      http.use_ssl = true
      http.open_timeout = 2
      http.read_timeout = 3
      http.write_timeout = 2
      http.max_retries = 0

      body = +""
      http.start do |client|
        client.request(request) do |response|
          raise Busy if response.is_a?(Net::HTTPTooManyRequests)
          return if response.is_a?(Net::HTTPNotFound)
          raise Unavailable unless response.is_a?(Net::HTTPOK)

          response.read_body do |chunk|
            raise Unavailable if body.bytesize + chunk.bytesize > RESPONSE_LIMIT

            body << chunk
          end
        end
      end
      body
    end

    def release_result(row, selected_format, format_choice, collection)
      id = row["id"].to_s
      heading = string(row["title"])
      return unless row["type"] == "release" && RELEASE_ID.match?(id) && heading

      tags = strings(row["format"])
      media = tags.select { |tag| PHYSICAL_FORMATS.include?(tag.downcase) }
      return if media.empty? || (selected_format && media.none? { |medium| medium.casecmp?(selected_format) })

      selected_size = VINYL_SIZES[format_choice]
      sizes = tags & VINYL_SIZES.values
      return if selected_size && sizes.any? && !sizes.include?(selected_size)

      formats = media.flat_map { |medium| display_formats(medium, sizes) }.uniq
      descriptions = tags - media - sizes
      if collection
        matches = formats.select { |format| collection.allows_music_format?(format) }
        return if matches.empty?

        matches &= [ "#{selected_size} Vinyl" ] if selected_size && sizes.include?(selected_size)
        catalog_formats = matches.filter_map { |format| collection.catalog_music_format(format, descriptions: descriptions) }.uniq
        return if selected_size && catalog_formats.any? && catalog_formats.exclude?(format_choice)
      end
      artist, separator, title = heading.partition(" - ")
      year = row["year"].to_s[/\A[1-9][0-9]{3}\z/]
      {
        id: id,
        title: title.strip.presence || heading,
        creator: (artist.strip.presence if separator.present?),
        year: year,
        date: year,
        country: string(row["country"]),
        format: formats.join(" + "),
        catalog_format: (catalog_formats.first if catalog_formats&.one?),
        disambiguation: descriptions.join(", ").presence,
        label: strings(row["label"]).join(", ").presence,
        catalog_number: string(row["catno"]),
        thumbnail_url: thumbnail_url(row["thumb"]),
        source_url: "#{RELEASE_URL}/#{id}"
      }.compact
    end

    def display_formats(medium, sizes)
      return sizes.map { |size| "#{size} Vinyl" } if medium.casecmp?("Vinyl") && sizes.any?

      { "cdr" => "CD-R", "minidisc" => "MiniDisc", "reel-to-reel" => "Reel-to-reel" }.fetch(medium.downcase, medium)
    end

    def artist_credit(values)
      credits = objects(values).filter_map do |artist|
        name = detail_text(artist["anv"], limit: 160) || detail_text(artist["name"], limit: 160)&.sub(/ \([0-9]+\)\z/, "")
        [ name, detail_text(artist["join"], limit: 24) ] if name
      end
      words = credits.map.with_index do |(name, join), index|
        next name if index == credits.length - 1

        case join
        when nil, "," then "#{name}, "
        when ";" then "#{name}; "
        else "#{name} #{join} "
        end
      end
      joined_detail(words, separator: "", limit: 160)
    end

    def release_formats(values)
      objects(values).filter_map do |format|
        name = detail_text(format["name"])
        next unless name && (PHYSICAL_FORMATS.include?(name.downcase) || PACKAGE_FORMATS.include?(name.downcase))

        quantity = format["qty"].to_s[/\A[1-9][0-9]{0,3}\z/]&.to_i
        { name: name, quantity: quantity, descriptions: detail_strings(format["descriptions"]), text: detail_text(format["text"]) }
      end
    end

    def declared_medium?(values)
      objects(values).any? do |format|
        name = detail_text(format["name"])
        name && PACKAGE_FORMATS.exclude?(name.downcase)
      end
    end

    def format_description(format)
      name = format[:name]
      name = "#{format[:quantity]} × #{name}" if format[:quantity].to_i > 1
      [ name, *format[:descriptions], format[:text] ].compact.join(", ")
    end

    def disc_count(vinyl)
      vinyl.sum { |format| format[:quantity] }.to_s if vinyl.any? && vinyl.all? { |format| format[:quantity] }
    end

    def playback_speed(vinyl)
      speeds_by_medium = vinyl.map do |format|
        tags = format[:descriptions]
        speeds = tags.filter_map { |tag| PLAYBACK_SPEEDS.find { |pattern, _| pattern.match?(tag) }&.last }
        speeds = [ "33⅓" ] if speeds.empty? && tags.any? { |tag| tag.casecmp?("LP") }
        speeds
      end
      speeds = speeds_by_medium.flatten.uniq.sort_by(&:to_i)
      return if speeds.empty? || (speeds.one? && speeds_by_medium.any?(&:empty?))

      "#{speeds.join(" / ")} RPM"
    end

    def edition_description(formats)
      parts = formats.flat_map do |format|
        tags = format[:descriptions].select { |description| EDITION_TAGS.include?(description.downcase) }
        [ *tags, format[:text] ].compact
      end
      joined_detail(parts.uniq)
    end

    def label_values(labels, key)
      labels.filter_map { |label| detail_text(label[key]) }.reject { |value| value.casecmp?("none") }.uniq
    end

    def release_barcode(identifiers)
      barcodes = objects(identifiers).select { |entry| entry["type"] == "Barcode" }.map do |entry|
        value = detail_text(entry["value"])&.gsub(/[[:space:]-]+/, "")
        value if BARCODE.match?(value.to_s)
      end.uniq
      barcodes.first if barcodes.size == 1
    end

    def tracklist(values)
      lines = objects(values).flat_map do |track|
        [ track_line(track), *objects(track["sub_tracks"]).map { |sub_track| track_line(sub_track) } ]
      end
      joined_detail(lines.compact, separator: "\n", limit: 10_000)
    end

    def track_line(track)
      title = detail_text(track["title"])
      return unless title

      [ detail_text(track["position"], limit: 24), title ].compact.join(" ")
    end

    def detail_strings(values)
      strings(values).filter_map { |value| detail_text(value) }.uniq
    end

    def joined_detail(values, separator: ", ", limit: 500)
      value = values.join(separator)
      value if value.length.between?(1, limit)
    end

    def detail_text(value, limit: 500)
      value = string(value)&.squish
      value if value && value.length.between?(1, limit) && !value.match?(/[[:cntrl:]]/)
    end

    def objects(values)
      values.is_a?(Array) ? values.grep(Hash) : []
    end

    def strings(values)
      values.is_a?(Array) ? values.filter_map { |value| string(value) }.uniq : []
    end

    def thumbnail_url(value)
      return unless value.is_a?(String) && value.bytesize.between?(1, 2_048)

      url = URI.parse(value)
      return unless url.is_a?(URI::HTTPS) && url.host == THUMBNAIL_HOST && url.port == 443
      return if url.userinfo || url.query || url.fragment

      path = URI::DEFAULT_PARSER.unescape(url.path)
      return unless path.ascii_only? && !path.match?(/[[:cntrl:]]/)

      filename = File.basename(path)
      return unless filename.match?(/\.(?:jpe?g|png|webp)\z/i)
      return if filename.match?(/\A(?:spacer|default|placeholder|no[-_]?image)/i)

      value
    rescue URI::InvalidURIError
      nil
    end

    def string(value)
      value.strip.presence if value.is_a?(String)
    end
end
