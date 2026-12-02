module MusicFormat
  CUSTOM = "__custom__".freeze

  VINYL = {
    "Vinyl" => [ "Vinyl" ],
    "12″ Vinyl" => [ '12" Vinyl' ],
    "10″ Vinyl" => [ '10" Vinyl' ],
    "7″ Vinyl" => [ '7" Vinyl' ]
  }.freeze
  VINYL_CHOICES = VINYL.keys.freeze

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

  def self.custom?(format)
    format.present? && !MUSICBRAINZ_BY_CHOICE.key?(format)
  end
end
