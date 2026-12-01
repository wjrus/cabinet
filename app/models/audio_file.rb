class AudioFile < ApplicationRecord
  MAX_BYTES = 100.megabytes
  CONTENT_TYPES = %w[audio/mpeg audio/flac].freeze

  belongs_to :item, inverse_of: :audio_files
  has_one_attached :file

  scope :published, -> { where(public_playback: true) }

  normalizes :label, with: ->(label) { label.strip }
  validates :label, presence: true, length: { maximum: 160 }
  validate :valid_attachment

  def attach_upload(upload)
    unless upload.is_a?(ActionDispatch::Http::UploadedFile)
      errors.add(:file, "is required")
      return false
    end

    unless upload.size.between?(1, MAX_BYTES)
      errors.add(:file, "must be nonempty and no larger than 100 MiB")
      return false
    end

    content_type = Marcel::MimeType.for(upload.tempfile)
    unless CONTENT_TYPES.include?(content_type)
      errors.add(:file, "must be MP3 or FLAC")
      return false
    end

    upload.rewind
    self.file = { io: upload.tempfile, filename: upload.original_filename, content_type: content_type, identify: false }
    true
  end

  private

  def valid_attachment
    if !file.attached?
      errors.add(:file, "is required")
    elsif !CONTENT_TYPES.include?(file.content_type) || !file.byte_size.between?(1, MAX_BYTES)
      errors.add(:file, "must be an MP3 or FLAC up to 100 MiB")
    end
  end
end
