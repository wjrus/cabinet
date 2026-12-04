require "csv"

class CollectionCsvExport
  COLUMNS = {
    "Cabinet item ID" => :id,
    "Title" => :title,
    "Creator" => :creator,
    "Format" => :format,
    "Year" => :year,
    "Barcode" => :barcode,
    "Discogs release ID" => :discogs_release_id,
    "Source URL" => :source_url,
    "Description" => :description,
    "Tracklist" => :tracklist,
    "MusicBrainz cover art ID" => :cover_art_mbid,
    "Public cover art" => :public_cover_art,
    "Added at" => :created_at,
    "Updated at" => :updated_at
  }.freeze

  FORMULA_START = /\A[[:space:]\p{Cf}']*(?:[[:cntrl:]]|[=+@＝＋－＠−\-])/
  TEXT_PREFIX = "[text] ".freeze

  def initialize(collection, include_private_notes: false)
    @columns = COLUMNS.dup
    @columns["MusicBrainz release ID"] = :musicbrainz_release_id if collection.vinyl?
    @columns["Private notes"] = :private_notes if include_private_notes
    @fields = collection.active_fields
    @last_item_id = collection.items.maximum(:id)
    @items = collection.items.select(*@columns.values, :field_values)
  end

  def each
    return enum_for(:each) unless block_given?

    yield csv_line(headers)
    return unless @last_item_id

    @items.find_each(finish: @last_item_id, batch_size: 250) do |item|
      values = @columns.values.map { |attribute| export_value(item[attribute]) }
      values.concat(@fields.map { |field| custom_value(item, field) })
      yield csv_line(values)
    end
  end

  private

  def headers
    used = (@columns.keys + [ "Private notes" ]).index_by(&:downcase)
    custom_headers = @fields.map do |field|
      label = export_value(field.fetch("label"))
      header = label
      suffix = 2
      while used.key?(header.downcase)
        header = "#{label} (#{suffix})"
        suffix += 1
      end
      used[header.downcase] = header
      header
    end
    @columns.keys + custom_headers
  end

  def custom_value(item, field)
    value = item.field_values[field.fetch("key")]
    return value if field.fetch("kind") == "number" && Item::CUSTOM_FIELD_NUMBER.match?(value.to_s)

    export_value(value)
  end

  def export_value(value)
    return value.iso8601 if value.respond_to?(:iso8601)
    return "#{TEXT_PREFIX}#{value}" if value.is_a?(String) && FORMULA_START.match?(value)

    value
  end

  def csv_line(values)
    CSV.generate_line(values, force_quotes: true, row_sep: "\r\n")
  end
end
