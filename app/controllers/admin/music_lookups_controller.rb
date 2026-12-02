module Admin
  class MusicLookupsController < BaseController
    def create
      fields = params.expect(music_lookup: [ :title, :creator, :catalog_number, :barcode, :format, :release_id, :cover, :item_id ])
      provider = MusicBrainz.new
      if fields.key?(:release_id)
        render json: { tracklist: provider.tracklist(release_id: fields[:release_id]) }
      elsif fields.key?(:cover) || fields.key?(:item_id)
        raise MusicBrainz::NotConfigured unless MusicBrainz.configured?

        render json: provider.search_cover(cover_phrases(fields), format: fields[:format])
      else
        render json: provider.search(**fields.to_h.symbolize_keys)
      end
    rescue CoverImage::Invalid => error
      render json: { error: "The cover photo #{error.message}." }, status: :unprocessable_content
    rescue CoverText::Unavailable, ActiveStorage::FileNotFoundError, ActiveStorage::IntegrityError
      render json: { error: "Cover text could not be read. Try another photo or search by title or artist." }, status: :unprocessable_content
    rescue MusicBrainz::InvalidQuery => error
      render json: { error: error.message }, status: :unprocessable_content
    rescue MusicBrainz::NotConfigured
      render json: { error: "MusicBrainz lookup is unavailable until a contact is configured." }, status: :service_unavailable
    rescue MusicBrainz::Busy
      response.headers["Retry-After"] = "2"
      render json: { error: "MusicBrainz is busy. Try again in a moment." }, status: :too_many_requests
    rescue MusicBrainz::Unavailable
      render json: { error: "MusicBrainz could not be reached. You can still enter the details manually." }, status: :bad_gateway
    end

    private
      def cover_phrases(fields)
        if fields.key?(:cover)
          return CoverText.read(CoverImage.prepare(fields[:cover]).fetch(:io))
        end

        item = Item.joins(:collection).merge(Collection.music).with_attached_cover.find_by(id: fields[:item_id])
        cover = item&.cover
        unless cover&.attached? && cover.byte_size.between?(1, CoverImage::MAX_BYTES) && cover.content_type == "image/webp"
          raise MusicBrainz::InvalidQuery, "Choose a front-cover photo first."
        end

        cover.open { |file| CoverText.read(file) }
      end
  end
end
