class ItemsController < ApplicationController
  before_action :vary_catalog_by_browser

  def show
    @collection = Collection.visibility_public.find_by!(slug: params[:collection_slug])
    @item = @collection.items.with_covers.find(params[:id])
  end
end
