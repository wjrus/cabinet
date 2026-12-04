module Catalog
  class DiscogsCoversController < BaseController
    def show
      collection = current_account.collections.music.find(params[:collection_id])
      item = collection.items.with_attached_cover.find(params[:item_id])
      thumbnail_url = cached_thumbnail(item.discogs_release_id) if item.discogs_cover_preview? && Discogs.configured?
      render json: { thumbnail_url: thumbnail_url }
    rescue Discogs::Busy
      response.headers["Retry-After"] = "1"
      head :too_many_requests
    rescue Discogs::Unavailable, Discogs::NotConfigured
      head :service_unavailable
    end

    private

    def cached_thumbnail(release_id)
      Rails.cache.fetch([ "discogs-thumbnail", release_id ], expires_in: 1.hour) do |_, options|
        url = Discogs.new.release_thumbnail(release_id: release_id)
        options.expires_in = 10.minutes unless url
        url
      end
    end
  end
end
