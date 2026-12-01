class Collection < ApplicationRecord
  FIELD_KEY = /\A[a-z0-9][a-z0-9_]{0,39}\z/
  PRESET_FIELDS = {
    "general" => "",
    "vinyl" => "label | Label\ncatalog_number | Catalog number\ncountry | Country\npressing | Pressing",
    "books" => "publisher | Publisher\nisbn | ISBN\nedition | Edition"
  }.freeze

  has_many :items, dependent: :destroy, inverse_of: :collection

  enum :visibility, { private: "private", public: "public" }, prefix: true, validate: true
  enum :preset, { general: "general", vinyl: "vinyl", books: "books" }, validate: true

  normalizes :name, with: ->(name) { name.strip }
  normalizes :slug, with: ->(slug) { slug.strip.downcase }
  validates :name, presence: true, length: { maximum: 100 }
  validates :slug, presence: true, uniqueness: true, length: { maximum: 100 },
    format: { with: /\A[a-z0-9]+(?:-[a-z0-9]+)*\z/, message: "can contain letters, numbers and hyphens" }
  validates :description, length: { maximum: 2_000 }

  before_validation :set_initial_slug, on: :create
  validate :validate_field_definitions

  def field_lines
    @field_lines || field_definitions.map { |field| "#{field.fetch("key")} | #{field.fetch("label")}" }.join("\n")
  end

  def field_lines=(text)
    @field_lines = text.to_s
    self.field_definitions = @field_lines.lines.filter_map do |line|
      next if line.blank?

      key, label = line.split("|", 2).map(&:strip)
      label ||= key
      key = label.parameterize(separator: "_") unless line.include?("|")
      { "key" => key, "label" => label }
    end
  end

  private

  def set_initial_slug
    self.slug = name.to_s.parameterize if slug.blank?
  end

  def validate_field_definitions
    if field_definitions.size > 24
      errors.add(:field_lines, "can contain up to 24 fields")
    elsif field_definitions.any? { |field| !FIELD_KEY.match?(field["key"]) || !field["label"].length.between?(1, 80) }
      errors.add(:field_lines, "need a label and a key using up to 40 letters, numbers or underscores")
    elsif field_definitions.pluck("key").uniq.size != field_definitions.size
      errors.add(:field_lines, "must use a different key for every field")
    end
  end
end
