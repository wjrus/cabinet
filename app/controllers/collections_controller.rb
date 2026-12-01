class CollectionsController < ApplicationController
  def index
    @collections = Collection.visibility_public.order(:name, :id)
  end

  def show
    @collection = Collection.visibility_public.find_by!(slug: params[:slug])
    @listing = ItemListing.new(@collection, params)
  end
end
