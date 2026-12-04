class Collection < ApplicationRecord
  FIELD_KEY = /\A[a-z0-9][a-z0-9_]{0,39}\z/
  FIELD_KINDS = %w[text number date choice].freeze
  MAX_ACTIVE_FIELDS = 24
  MAX_FIELDS = 100
  MAX_FIELD_OPTIONS = 40
  MAX_OPTION_LENGTH = 120
  MAX_FORMAT_CHOICES = 24
  MUSIC_PRESETS = %w[vinyl compact_disc].freeze
  RELEASE_FIELDS = { "label" => "Label", "catalog_number" => "Catalog number", "country" => "Country", "pressing" => "Pressing" }.freeze
  VINYL_FIELDS = RELEASE_FIELDS.merge(
    "release_date" => "Release date",
    "disc_count" => "Disc count",
    "playback_speed" => "Playback speed",
    "edition" => "Edition",
    "matrix_runout" => "Matrix / runout",
    "genres" => "Genres",
    "styles" => "Styles"
  ).freeze
  PRESET_FIELDS = {
    "vinyl" => VINYL_FIELDS,
    "compact_disc" => RELEASE_FIELDS,
    "books" => { "publisher" => "Publisher", "isbn" => "ISBN", "edition" => "Edition" }
  }.freeze

  belongs_to :owner, class_name: "CatalogAccount", inverse_of: :collections
  has_many :items, dependent: :destroy, inverse_of: :collection

  enum :visibility, { private: "private", public: "public" }, prefix: true, validate: true
  enum :preset, { vinyl: "vinyl", compact_disc: "compact_disc", books: "books", general: "general" }, validate: true
  scope :music, -> { where(preset: MUSIC_PRESETS) }

  normalizes :name, with: ->(name) { name.strip }
  normalizes :slug, with: ->(slug) { slug.strip.downcase }
  normalizes :format_choices, with: ->(choices) {
    if choices.is_a?(Array)
      choices.map { |choice| choice.is_a?(String) ? choice.strip : choice }.reject { |choice| choice == "" }
    else
      choices
    end
  }
  validates :name, presence: true, length: { maximum: 100 }
  validates :slug, presence: true, uniqueness: true, length: { maximum: 100 },
    format: { with: /\A[a-z0-9]+(?:-[a-z0-9]+)*\z/, message: "can contain letters, numbers and hyphens" }
  validates :description, length: { maximum: 2_000 }

  before_validation :set_initial_slug, on: :create
  validate :validate_field_definitions
  validate :validate_format_choices
  after_save :clear_schema_draft

  def schema_fields
    return @schema_fields if @schema_fields
    return preset_fields if new_record? && field_definitions.empty?

    schema_fields_from(field_definitions)
  end

  def schema_fields=(rows)
    rows = rows.to_h.values unless rows.is_a?(Array)
    submission_limit = MAX_FIELDS + VINYL_FIELDS.size
    @schema_limit_exceeded = rows.size > submission_limit
    @schema_fields = rows.first(submission_limit).map { |row| normalize_field(row.to_h.stringify_keys) }
  end

  def active_fields
    schema_fields.reject { |field| field["archived"] }
  end

  def vinyl_standard_field?(key)
    vinyl? && VINYL_FIELDS.key?(key)
  end

  def music?
    MUSIC_PRESETS.include?(preset)
  end

  def effective_format_choices
    return MusicFormat::VINYL_SIZES.keys if vinyl?
    return MusicFormat::COMPACT_DISC_TYPES if compact_disc?

    format_choices || []
  end

  def allows_music_format?(format)
    return MusicFormat::VINYL_MEDIA.include?(format.to_s.tr('"', "″")) if vinyl?

    compact_disc? && (MusicFormat::COMPACT_DISC_MEDIA.include?(format) || MusicFormat::COMPACT_DISC_TYPES.include?(format))
  end

  def catalog_music_format(format, descriptions: [])
    return unless allows_music_format?(format)
    return MusicFormat.vinyl_size(format, descriptions) if vinyl?

    MusicFormat.compact_disc_type(format, descriptions)
  end

  def reload(...)
    super.tap { clear_schema_draft }
  end

  private

  def set_initial_slug
    return if slug.present?

    base = name.to_s.parameterize
    base = "collection" if base.blank? && name.present?
    self.slug = if Collection.exists?(slug: base)
      "#{base.first(87).delete_suffix('-')}-#{SecureRandom.hex(6)}"
    else
      base.first(100).delete_suffix("-")
    end
  end

  def validate_field_definitions
    fields = @schema_fields ? merge_schema_draft : schema_fields
    custom_fields = fields.reject { |field| vinyl_standard_field?(field.fetch("key")) }
    field_type = vinyl? ? "custom fields" : "fields"
    if @schema_limit_exceeded || custom_fields.size > MAX_FIELDS
      errors.add(:schema_fields, "can contain up to #{MAX_FIELDS} #{field_type} including archived fields")
    end
    if custom_fields.count { |field| !field["archived"] } > MAX_ACTIVE_FIELDS
      errors.add(:schema_fields, "can contain up to #{MAX_ACTIVE_FIELDS} active #{field_type}")
    end

    keys = fields.pluck("key")
    errors.add(:schema_fields, "contain an invalid internal key") unless keys.all? { |key| FIELD_KEY.match?(key) }
    errors.add(:schema_fields, "must use a different key for every field") if keys.uniq.size != fields.size
    fields.each { |field| validate_schema_field(field) }

    if errors[:schema_fields].empty? && (@schema_fields || (new_record? && field_definitions.empty?))
      self.field_definitions = fields
    end
  end

  def merge_schema_draft
    stored = (persisted? ? schema_fields_from(field_definitions_in_database) : preset_fields).index_by { |field| field.fetch("key") }
    submitted = @schema_fields.map do |field|
      key = field.fetch("key")
      if key.blank?
        field.merge("key" => "field_#{SecureRandom.hex(12)}")
      else
        existing = stored[key]
        if existing.nil?
          errors.add(:schema_fields, "contain an unknown field. Reload the collection settings and try again.")
        elsif existing["kind"] != field["kind"]
          errors.add(:schema_fields, "cannot change the type of #{existing.fetch("label")}")
        end
        field
      end
    end
    submitted + stored.except(*submitted.pluck("key")).values
  end

  def validate_schema_field(field)
    label = field.fetch("label")
    errors.add(:schema_fields, "need a label up to 80 characters") unless label.length.between?(1, 80)
    errors.add(:schema_fields, "must use a supported field type") unless FIELD_KINDS.include?(field["kind"])
    return unless field["kind"] == "choice"

    options = field.fetch("options")
    unless options.size.between?(1, MAX_FIELD_OPTIONS) && options.all? { |option| option.length <= MAX_OPTION_LENGTH }
      errors.add(:schema_fields, "need 1–#{MAX_FIELD_OPTIONS} choices of up to #{MAX_OPTION_LENGTH} characters for #{label.presence || "a choice field"}")
    end
    if options.map(&:downcase).uniq.size != options.size
      errors.add(:schema_fields, "need distinct choices for #{label.presence || "a choice field"}")
    end
  end

  def preset_fields
    PRESET_FIELDS.fetch(preset, {}).map { |key, label| normalize_field({ "key" => key, "label" => label }) }
  end

  def schema_fields_from(definitions)
    fields = definitions.map { |field| normalize_field(field) }
    return fields unless vinyl?

    keys = fields.pluck("key")
    fields + preset_fields.reject { |field| keys.include?(field.fetch("key")) }
  end

  def normalize_field(field)
    kind = field.fetch("kind", "text").to_s
    options = case field["options"]
    when Array then field["options"]
    when String then field["options"].each_line
    else []
    end
    {
      "key" => field["key"].to_s,
      "label" => field["label"].to_s.strip,
      "kind" => kind,
      "archived" => [ true, "1" ].include?(field["archived"]),
      "options" => kind == "choice" ? options.lazy.map { |option| option.to_s.strip }.reject(&:empty?).take(MAX_FIELD_OPTIONS + 1).force : []
    }
  end

  def clear_schema_draft
    @schema_fields = nil
    @schema_limit_exceeded = false
  end

  def validate_format_choices
    return if format_choices.nil?

    unless format_choices.is_a?(Array) && format_choices.size <= MAX_FORMAT_CHOICES &&
        format_choices.all? { |choice| choice.is_a?(String) && choice.length.between?(1, 160) && choice != MusicFormat::CUSTOM }
      errors.add(:format_choices, "can contain up to #{MAX_FORMAT_CHOICES} format names of up to 160 characters")
      return
    end

    if format_choices.map(&:downcase).uniq.size != format_choices.size
      errors.add(:format_choices, "must use distinct format names")
    end
  end
end
