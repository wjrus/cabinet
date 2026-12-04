class CatalogAccount < ApplicationRecord
  THEMES = %w[system light dark].freeze
  DISPLAY_NAME_LIMIT = 120
  GOOGLE_AVATAR_URL_LIMIT = 2_048
  GOOGLE_AVATAR_HOSTS = %w[lh3.googleusercontent.com lh4.googleusercontent.com lh5.googleusercontent.com lh6.googleusercontent.com].freeze

  has_secure_password

  has_many :collections, foreign_key: :owner_id, inverse_of: :owner

  normalizes :email, with: ->(email) { email.strip.downcase }
  validates :email, presence: true, uniqueness: true, length: { maximum: 254 }, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :password, length: { minimum: 12 }, if: -> { password.present? }
  validates :theme, inclusion: { in: THEMES }
  validates :collection_view, inclusion: { in: ItemListing::PAGE_SIZES.keys }
  validates :grid_page_size, inclusion: { in: ItemListing::PAGE_SIZES.fetch("grid") }
  validates :list_page_size, inclusion: { in: ItemListing::PAGE_SIZES.fetch("list") }
  validates :display_name, length: { maximum: DISPLAY_NAME_LIMIT }
  validate :validate_google_avatar_url

  def self.trusted_google_avatar_url?(value)
    return false unless value.is_a?(String) && value.bytesize.between?(1, GOOGLE_AVATAR_URL_LIMIT)

    url = URI.parse(value)
    url.is_a?(URI::HTTPS) && GOOGLE_AVATAR_HOSTS.include?(url.host&.downcase) && url.port == 443 && url.userinfo.nil?
  rescue URI::InvalidURIError
    false
  end

  def session_key
    Digest::SHA256.hexdigest(password_digest)
  end

  def page_size_for(view)
    view == "list" ? list_page_size : grid_page_size
  end

  private

  def validate_google_avatar_url
    return if google_avatar_url.nil? || self.class.trusted_google_avatar_url?(google_avatar_url)

    errors.add(:google_avatar_url, "must be a Google profile image URL")
  end
end
