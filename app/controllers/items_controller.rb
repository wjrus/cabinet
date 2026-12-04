class ItemsController < ApplicationController
  before_action :no_store, if: :current_account

  def show
    @collection = Collection.visibility_public.find_by!(slug: params[:collection_slug])
    @item = @collection.items.with_covers.find(params[:id])
  end
end
