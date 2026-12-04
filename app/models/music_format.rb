module MusicFormat
  CUSTOM = "__custom__".freeze

  VINYL_SIZES = {
    "12″ Vinyl" => [ '12" Vinyl' ],
    "10″ Vinyl" => [ '10" Vinyl' ],
    "7″ Vinyl" => [ '7" Vinyl' ]
  }.freeze
  VINYL = { "Vinyl" => [ "Vinyl" ] }.merge(VINYL_SIZES).freeze
  VINYL_CHOICES = VINYL.keys.freeze
  VINYL_MEDIA = (VINYL_CHOICES + [ "Quad Vinyl", "VinylDisc (Vinyl side)" ]).freeze

  COMPACT_DISC_MEDIA = [
    "CD", "CDr", "CD-R", "SACD", "HDCD", "HQCD", "Blu-spec CD", "SHM-CD", "DTS CD", "Mixed Mode CD", "Data CD",
    "Copy Control CD", "8cm CD", "8cm CD-R", "CD+G", "Minimax CD", "Hybrid SACD", "Hybrid SACD (CD layer)",
    "Hybrid SACD (SACD layer)", "SHM-SACD", "DualDisc (CD side)", "VinylDisc (CD side)"
  ].freeze
  COMPACT_DISC_TYPES = [ "Album", "EP", "Single", "Compilation", "Box Set", "Other CD" ].freeze
  COMPACT_DISC_TYPE_BY_DESCRIPTION = {
    "Box Set" => %w[box_set],
    "Compilation" => %w[comp compilation],
    "EP" => %w[ep],
    "Single" => %w[single maxi_single mini_single],
    "Album" => %w[album mini_album]
  }.freeze

  GROUPS = {
    "Records" => VINYL.merge("78 RPM Shellac" => [ "Shellac" ]),
    "Discs" => {
      "CD" => [ "CD" ],
      "CD-R" => [ "CD-R" ],
      "SACD" => [ "SACD" ],
      "MiniDisc" => [ "MiniDisc" ]
    },
    "Tape" => {
      "Cassette" => [ "Cassette" ],
      "8-track" => [ "8-Track Cartridge" ],
      "Reel-to-reel" => [ "Reel-to-reel" ]
    }
  }.freeze

  MUSICBRAINZ_BY_CHOICE = GROUPS.values.reduce({}, :merge).freeze

  def self.vinyl_sleeve?(format)
    VINYL_CHOICES.include?(format)
  end

  def self.vinyl_size(format, descriptions)
    explicit_format = format.tr('"', "″")
    return explicit_format if VINYL_SIZES.key?(explicit_format)

    sizes = descriptions.filter_map do |description|
      size = description.to_s.strip[/\A(12|10|7)\s*(?:["″]|-?inch)(?:\s+vinyl)?\z/i, 1]
      "#{size}″ Vinyl" if size
    end.uniq
    return sizes.first if sizes.one?
    return if sizes.many?

    "12″ Vinyl" if descriptions.any? { |description| description.to_s.strip.casecmp?("LP") }
  end

  def self.compact_disc_type(format, descriptions)
    return format if COMPACT_DISC_TYPES.include?(format)

    tags = descriptions.map { |description| description.to_s.strip.downcase.tr(" -", "__") }
    entry = COMPACT_DISC_TYPE_BY_DESCRIPTION.find { |_type, aliases| aliases.intersect?(tags) }
    entry ? entry.first : "Other CD"
  end
end
