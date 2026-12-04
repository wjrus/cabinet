class CollectionsController < ApplicationController
  before_action :vary_catalog_by_browser

  def index
    @collections = Collection.visibility_public.order(:name, :id)
  end

  def show
    @collection = Collection.visibility_public.find_by!(slug: params[:slug])
    @listing = ItemListing.new(@collection, params, account: current_account)
  end
end
