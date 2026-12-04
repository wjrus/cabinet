class CollectionPreferencesController < ApplicationController
  before_action :no_store, :require_account

  def update
    catalog = params[:surface] == "catalog"
    collection = (catalog ? current_account.collections : Collection.visibility_public).find(params[:collection_id])
    view = params[:view]
    return head :unprocessable_content unless ItemListing::PAGE_SIZES.key?(view) && (!catalog || view == "list")

    attributes = catalog ? {} : { collection_view: view }
    if params.key?(:per_page)
      size = ItemListing.valid_page_size(params[:per_page], view)
      return head :unprocessable_content unless size

      attributes[view == "list" ? :list_page_size : :grid_page_size] = size
    end
    current_account.update!(attributes)

    filters = params.permit(:q, :format_filter, :sort, :page).to_h
    filters.delete("page") if size
    filters.merge!(view: view, per_page: current_account.page_size_for(view))
    destination = if catalog
      my_collection_path(collection, filters)
    else
      collection_path(collection.slug, filters)
    end
    redirect_to destination, status: :see_other
  end
end
