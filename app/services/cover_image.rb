class CoverImage
  class Invalid < StandardError; end

  MAX_BYTES = 15.megabytes
  MAX_PIXELS = 48_000_000
  CONTENT_TYPES = %w[image/jpeg image/png image/webp].freeze

  def self.prepare(upload)
    unless upload.is_a?(ActionDispatch::Http::UploadedFile) && upload.size.between?(1, MAX_BYTES)
      raise Invalid, "must be an image of 15 MB or less"
    end

    type = Marcel::MimeType.for(upload.tempfile)
    raise Invalid, "must be a JPEG, PNG or WebP image" unless CONTENT_TYPES.include?(type)

    upload.rewind
    image = Vips::Image.new_from_buffer(upload.read, "", access: :sequential, fail_on: :error)
    raise Invalid, "must be 48 megapixels or less" if image.width * image.height > MAX_PIXELS

    image = image.autorot.thumbnail_image(2_400, height: 2_400, size: :down)
    contents = image.write_to_buffer(".webp", Q: 91, keep: :none)
    { io: StringIO.new(contents), filename: "cover.webp", content_type: "image/webp", identify: false }
  rescue Vips::Error
    raise Invalid, "could not be read"
  end
end
