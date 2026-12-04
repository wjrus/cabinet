module Catalog
  class DiscogsCoversController < BaseController
    before_action :set_item
    rescue_from Discogs::Busy, with: :retry_later
    rescue_from Discogs::Unavailable, Discogs::NotConfigured, with: -> { head :service_unavailable }

    def show
      url = eligible_thumbnail
      url = image_my_collection_item_discogs_cover_path(@collection, @item) if url && discogs_cover_proxy_enabled?
      render json: { thumbnail_url: url }
    end

    def image
      return head :not_found unless discogs_cover_proxy_enabled?

      url = eligible_thumbnail
      cover = DiscogsCoverCache.new.fetch(url) if url
      return head :not_found unless cover

      send_data cover.body, type: cover.content_type, disposition: "inline"
    end

    private

    def set_item
      @collection = current_account.collections.music.find(params[:collection_id])
      @item = @collection.items.with_attached_cover.find(params[:item_id])
    end

    def eligible_thumbnail
      DiscogsCoverCache.resolve_url(@item.discogs_release_id) if @item.discogs_cover_preview? && Discogs.configured?
    end

    def retry_later
      response.headers["Retry-After"] = "1"
      head :too_many_requests
    end
  end
end
