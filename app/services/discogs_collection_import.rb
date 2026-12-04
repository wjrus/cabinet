require "csv"

class DiscogsCollectionImport
  class Invalid < StandardError; end

  MAX_BYTES = 10.megabytes
  MAX_ROWS = 10_000
  REQUIRED_HEADERS = %w[title format release_id].freeze
  LOOKUP_HEADERS = (REQUIRED_HEADERS + [ "artist", "label", "catalog#", "released", "country", "barcode" ]).freeze
  MEDIUM_ALIASES = {
    "lp" => "Vinyl", "vinyl" => "Vinyl", "cd" => "CD", "cdr" => "CD-R", "cd-r" => "CD-R", "sacd" => "SACD"
  }.freeze
  VINYL_SIZES = Discogs::VINYL_SIZES.invert.freeze

  def initialize(collection)
    @collection = collection
  end

  def import(io)
    entries, skipped = parse(io)
    counts = { created: 0, existing: 0, skipped: skipped }

    @collection.with_lock do
      raise Invalid, "Choose a Vinyl or Compact Disc collection for this import." unless @collection.music?

      remaining = @collection.items.where(discogs_release_id: entries.pluck(:discogs_release_id))
        .group(:discogs_release_id).count
      fields = @collection.active_fields.index_by { |field| field.fetch("key") }
      entries.each do |entry|
        media = format_parts(entry.fetch(:format))
        matching = matching_media(media)
        format = catalog_format(media, matching)
        release_id = entry.fetch(:discogs_release_id)
        if format.nil?
          counts[:skipped] += 1
        elsif remaining.fetch(release_id, 0).positive?
          remaining[release_id] -= 1
          counts[:existing] += 1
        elsif create_item(entry.merge(format: format), fields, matching)
          counts[:created] += 1
        else
          counts[:skipped] += 1
        end
      end
    end
    counts
  end

  private
    def parse(io)
      csv = CSV.new(read_file(io), headers: true, return_headers: true, skip_blanks: true, max_field_size: 64.kilobytes)
      headers = csv.shift&.headers&.map { |header| header.to_s.strip.downcase }
      unless headers && REQUIRED_HEADERS.all? { |header| headers.include?(header) }
        raise Invalid, "Choose a Discogs Collection CSV with Title, Format and release_id columns."
      end
      if headers.select { |header| LOOKUP_HEADERS.include?(header) }.tally.values.any? { |count| count > 1 }
        raise Invalid, "The CSV contains duplicate release columns."
      end

      entries = []
      skipped = 0
      csv.each.with_index do |row, index|
        raise Invalid, "Choose a Discogs Collection CSV with up to 10,000 rows." if index >= MAX_ROWS

        if (entry = entry_from(headers.zip(row.fields).to_h))
          entries << entry
        else
          skipped += 1
        end
      end
      [ entries, skipped ]
    rescue CSV::MalformedCSVError, EncodingError
      raise Invalid, "The file could not be read as a Discogs Collection CSV."
    end

    def read_file(io)
      raise Invalid, "Choose a Discogs Collection CSV file." unless io.respond_to?(:read)

      data = io.read(MAX_BYTES + 1)
      raise Invalid, "The CSV file is empty." if data.nil? || data.empty?
      raise Invalid, "Choose a CSV file of 10 MB or less." if data.bytesize > MAX_BYTES

      csv = data.dup.force_encoding(Encoding::UTF_8)
      unless csv.valid_encoding? && !csv.include?("\0")
        raise Invalid, "Choose a UTF-8 Discogs Collection CSV."
      end

      csv.delete_prefix("\uFEFF")
    rescue IOError, SystemCallError
      raise Invalid, "The CSV file could not be read."
    end

    def entry_from(row)
      release_id = text(row["release_id"])
      title = text(row["title"])
      format = text(row["format"])
      return unless release_id && Discogs::RELEASE_ID.match?(release_id) && title && title.length <= 240 && format

      released = text(row["released"])
      {
        title: title,
        creator: text(row["artist"]).to_s,
        year: released.to_s[/\A([1-9][0-9]{3})(?:\z|-)/, 1],
        format: format,
        discogs_release_id: release_id,
        barcode: barcode(row["barcode"]),
        field_values: {
          "label" => text(row["label"]), "catalog_number" => text(row["catalog#"]),
          "country" => text(row["country"]), "pressing" => format,
          "release_date" => (ReleaseMetadata.date(released) if @collection.vinyl?)
        }.compact
      }
    end

    def format_parts(format)
      format.split(/\s+\+\s+/).map do |part|
        name, *descriptions = part.split(",").map(&:strip)
        quantity = 1
        name = name.to_s.sub(/\A([0-9]+)\s*[x×]\s*/i) do
          digits = Regexp.last_match(1)
          quantity = digits.length <= 4 ? digits.to_i : 0
          ""
        end
        [ name, descriptions, quantity ]
      end
    end

    def matching_media(media)
      media.filter_map do |name, descriptions, quantity|
        medium = VINYL_SIZES[name] || MEDIUM_ALIASES.fetch(name.downcase, name)
        # A release classification such as Box Set is not a physical medium.
        next if MusicFormat::COMPACT_DISC_TYPES.include?(medium)

        [ medium, [ name, *descriptions ], quantity ] if @collection.allows_music_format?(medium)
      end
    end

    def catalog_format(media, matching)
      return if matching.empty?

      release_descriptions = media.flat_map do |name, descriptions|
        case name.downcase
        when "box set" then [ name, *descriptions ]
        when "all media" then descriptions
        else []
        end
      end
      matching.filter_map do |medium, descriptions|
        @collection.catalog_music_format(medium, descriptions: descriptions + release_descriptions)
      end.first.to_s
    end

    def barcode(value)
      code = value.to_s.gsub(/[[:space:]-]+/, "")
      code.match?(/\A[[:alnum:]]{1,40}\z/) ? code : ""
    end

    def create_item(entry, fields, matching)
      metadata = entry.fetch(:field_values)
      if @collection.vinyl?
        quantities = matching.map { |_medium, _descriptions, quantity| quantity }
        metadata = metadata.merge("disc_count" => quantities.sum.to_s) if quantities.all?(&:positive?)
      end

      values = metadata.select do |key, value|
        field = fields[key]
        value.length <= 500 && field &&
          (field["kind"] == "text" || (field["kind"] == "choice" && field.fetch("options").include?(value)))
      end
      Item.new(entry.merge(collection: @collection, field_values: values)).save
    end

    def text(value)
      value&.strip&.presence
    end
end
