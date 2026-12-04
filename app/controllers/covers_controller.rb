class CoversController < ApplicationController
  SIZES = { "thumb" => 480, "detail" => 1_200 }.freeze

  def show
    item = Item.joins(:collection).merge(visible_collections)
      .with_covers.find(params[:id])
    cover = params[:side] == "back" ? item.back_cover : item.cover
    raise ActiveRecord::RecordNotFound unless cover.attached?

    size = SIZES.fetch(params[:size])
    if item.collection.visibility_public?
      return unless stale?(etag: [ cover.blob, size ], public: false)
    else
      no_store
    end

    image = cover.variant(resize_to_limit: [ size, size ], format: :webp, saver: { Q: 86, keep: :none }).processed
    send_data image.download, type: "image/webp", disposition: :inline
  end

  private

  def visible_collections
    scope = Collection.visibility_public
    current_account ? scope.or(Collection.where(owner_id: current_account.id)) : scope
  end
end
