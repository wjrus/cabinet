module Catalog
  class MusicLookupsController < BaseController
    def create
      fields = params.expect(music_lookup: [ :provider, :collection_id, :title, :creator, :catalog_number, :barcode, :format, :page,
        :release_id, :discogs_release_id, :cover, :item_id, :artwork_musicbrainz_id, :artwork_discogs_id ])
      source = fields.delete(:provider).presence || "musicbrainz"
      query = fields.slice(:title, :creator, :catalog_number, :barcode, :format).to_h.symbolize_keys
      collection = lookup_collection(fields[:collection_id])
      item = lookup_item(fields[:item_id], collection) if fields.key?(:item_id)
      if fields.key?(:artwork_musicbrainz_id) || fields.key?(:artwork_discogs_id)
        mbid = CoverArtArchive.new.resolve(musicbrainz_id: fields[:artwork_musicbrainz_id], discogs_id: fields[:artwork_discogs_id])
        render json: { cover_art_mbid: mbid, cover_art_url: CoverArtArchive.image_url(mbid) }
      elsif source == "discogs" && fields.key?(:discogs_release_id)
        raise Discogs::InvalidQuery, "Choose a Vinyl collection for pressing details." unless collection&.vinyl?

        release = Discogs.new.release_details(release_id: fields[:discogs_release_id], collection:)
        if release
          render json: { release: }
        else
          render json: { error: "Discogs could not find this release." }, status: :not_found
        end
      elsif source == "discogs"
        result = Discogs.new.search(**query, page: fields[:page] || 1, collection: collection)
        counts = pressing_counts(collection, result.fetch(:releases))
        releases = result.fetch(:releases).map { |release| release.merge(copies: counts.fetch(release.fetch(:id), 0)) }
        render json: result.merge(provider: "discogs", releases:)
      elsif source != "musicbrainz"
        render json: { error: "Choose a lookup provider." }, status: :unprocessable_content
      elsif fields.key?(:release_id)
        render json: { tracklist: MusicBrainz.new.tracklist(release_id: fields[:release_id]) }
      elsif fields.key?(:cover) || fields.key?(:item_id)
        raise MusicBrainz::NotConfigured unless MusicBrainz.configured?

        render json: MusicBrainz.new.search_cover(cover_phrases(fields[:cover], item), format: fields[:format], collection: collection)
      else
        render json: MusicBrainz.new.search(**query, collection: collection)
      end
    rescue CoverImage::Invalid => error
      render json: { error: "The cover photo #{error.message}." }, status: :unprocessable_content
    rescue CoverText::Unavailable, ActiveStorage::FileNotFoundError, ActiveStorage::IntegrityError
      render json: { error: "Cover text could not be read. Try another photo or search by title or artist." }, status: :unprocessable_content
    rescue MusicBrainz::InvalidQuery, Discogs::InvalidQuery => error
      render json: { error: error.message }, status: :unprocessable_content
    rescue MusicBrainz::NotConfigured
      render json: { error: "MusicBrainz lookup is unavailable until a contact is configured." }, status: :service_unavailable
    rescue Discogs::NotConfigured
      render json: { error: "Discogs lookup is unavailable until a personal access token is configured." }, status: :service_unavailable
    rescue MusicBrainz::Busy, Discogs::Busy
      response.headers["Retry-After"] = "2"
      render json: { error: "#{source == 'discogs' ? 'Discogs' : 'MusicBrainz'} is busy. Try again in a moment." }, status: :too_many_requests
    rescue MusicBrainz::Unavailable, Discogs::Unavailable
      render json: { error: "#{source == 'discogs' ? 'Discogs' : 'MusicBrainz'} could not be reached. You can still enter the details manually." }, status: :bad_gateway
    end

    private
      def lookup_collection(id)
        return if id.blank?

        collection = current_account.collections.find(id)
        return collection if collection.music?

        raise MusicBrainz::InvalidQuery, "Choose a vinyl or compact disc collection."
      end

      def lookup_item(id, collection)
        items = collection ? collection.items : Item.where(collection_id: current_account.collections.music.select(:id))
        items.with_attached_cover.find(id)
      end

      def pressing_counts(collection, releases)
        return {} if !collection || releases.empty?

        collection.items.where(discogs_release_id: releases.pluck(:id)).group(:discogs_release_id).count
      end

      def cover_phrases(upload, item)
        return CoverText.read(CoverImage.prepare(upload).fetch(:io)) if upload

        cover = item&.cover
        unless cover&.attached? && cover.byte_size.between?(1, CoverImage::MAX_BYTES) && cover.content_type == "image/webp"
          raise MusicBrainz::InvalidQuery, "Choose a front-cover photo first."
        end

        cover.open { |file| CoverText.read(file) }
      end
  end
end
