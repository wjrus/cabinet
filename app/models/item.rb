class Item < ApplicationRecord
  CUSTOM_FIELD_NUMBER = /\A[+-]?(?:\d+(?:\.\d+)?|\.\d+)\z/
  CUSTOM_FIELD_DATE = /\A(?!0000)\d{4}-\d{2}-\d{2}\z/
  DISCOGS_RELEASE_ID_MAX_LENGTH = 20

  belongs_to :collection, counter_cache: true, inverse_of: :items

  has_one_attached :cover
  has_one_attached :back_cover
  has_many :audio_files, dependent: :destroy, inverse_of: :item

  attr_accessor :remove_cover, :remove_back_cover

  scope :with_covers, -> { with_attached_cover.with_attached_back_cover }

  normalizes :title, :creator, :format, :source_url, with: ->(text) { text.strip }
  normalizes :barcode, with: ->(text) { text.gsub(/[[:space:]-]+/, "") }
  normalizes :discogs_release_id, with: ->(text) { text.strip.presence }
  normalizes :musicbrainz_release_id, :cover_art_mbid, with: ->(text) { text.strip.downcase.presence }

  validates :title, presence: true, length: { maximum: 240 }
  validates :creator, :format, length: { maximum: 160 }
  validates :format, inclusion: { in: ->(item) { item.collection.effective_format_choices } },
    if: -> { collection&.music? }, allow_blank: true
  validates :year, numericality: { only_integer: true, in: 1..9999 }, allow_nil: true
  validates :barcode, format: { with: /\A[[:alnum:]]{1,40}\z/ }, allow_blank: true
  validates :description, :private_notes, :tracklist, length: { maximum: 10_000 }
  validates :source_url, length: { maximum: 500 }
  validates :discogs_release_id, length: { maximum: DISCOGS_RELEASE_ID_MAX_LENGTH },
    format: { with: /\A[1-9][0-9]*\z/, message: "must be a positive number using digits only" }, allow_nil: true
  validates :musicbrainz_release_id, :cover_art_mbid,
    format: { with: MusicBrainz::RELEASE_ID, message: "must be a MusicBrainz release UUID" }, allow_nil: true
  validates :cover_art_mbid, presence: true, if: :public_cover_art?
  validate :validate_source_url
  validate :validate_field_values

  def self.matching(query, field_keys:, private_search: false)
    return all if query.blank?

    pattern = "%#{sanitize_sql_like(query)}%"
    matches = where(<<~SQL.squish, pattern: pattern)
      title ILIKE :pattern OR creator ILIKE :pattern OR format ILIKE :pattern OR
      barcode ILIKE :pattern OR description ILIKE :pattern OR tracklist ILIKE :pattern OR
      CAST(year AS text) ILIKE :pattern
    SQL
    matches = matches.or(where("private_notes ILIKE ?", pattern)) if private_search
    if field_keys.any?
      matches = matches.or(where(<<~SQL.squish, keys: field_keys, pattern: pattern))
        EXISTS (SELECT 1 FROM jsonb_each_text(items.field_values) AS fields(key, value)
          WHERE fields.key IN (:keys) AND fields.value ILIKE :pattern)
      SQL
    end
    matches
  end

  def self.in_display_order(sort)
    case sort
    when "title" then order(Arel.sql("lower(title)"), :id)
    when "creator" then order(Arel.sql("NULLIF(lower(creator), '') NULLS LAST, lower(title)"), :id)
    when "year" then order(Arel.sql("year DESC NULLS LAST, lower(title)"), :id)
    else order(created_at: :desc, id: :desc)
    end
  end

  def tracks
    tracklist.lines.map(&:strip).reject(&:blank?)
  end

  def discogs_cover_preview?
    discogs_release_id.present? && cover_art_mbid.blank? && !cover.attached?
  end

  def source_link
    url = URI.parse(source_url)
    url if url.is_a?(URI::HTTP) && url.host.present? && url.userinfo.nil?
  rescue URI::InvalidURIError
    nil
  end

  private

  def validate_field_values
    if field_values.values.any? { |value| !value.is_a?(String) || value.length > 500 }
      errors.add(:field_values, "must be 500 characters or fewer per field")
      return
    end

    collection&.active_fields&.each do |field|
      key = field.fetch("key")
      value = field_values[key]
      next if value.blank?

      message = case field.fetch("kind")
      when "number"
        "must be a decimal number of up to 40 characters" unless value.length <= 40 && CUSTOM_FIELD_NUMBER.match?(value)
      when "date"
        "must be a valid calendar date" unless valid_custom_field_date?(value)
      when "choice"
        unless field.fetch("options").include?(value) || field_values_in_database&.[](key) == value
          "must be one of the listed options"
        end
      end
      errors.add(:base, "#{field.fetch("label")} #{message}") if message
    end
  end

  def valid_custom_field_date?(value)
    CUSTOM_FIELD_DATE.match?(value) && Date.valid_date?(*value.split("-").map(&:to_i), Date::GREGORIAN)
  end

  def validate_source_url
    return if source_url.blank?

    errors.add(:source_url, "must be an HTTP or HTTPS URL") unless source_link
  end
end
