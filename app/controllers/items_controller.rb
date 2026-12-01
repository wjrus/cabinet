class ItemsController < ApplicationController
  def show
    @collection = Collection.visibility_public.find_by!(slug: params[:collection_slug])
    @item = @collection.items.with_covers.find(params[:id])
  end
end
