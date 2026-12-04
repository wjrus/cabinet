module Catalog
  class CollectionExportsController < BaseController
    before_action :set_collection
    helper_method :collection_destination

    def new
    end

    def show
      export = CollectionCsvExport.new(@collection, include_private_notes: params[:include_private_notes] == "1")
      send_file_headers!(filename: "cabinet-#{@collection.slug}.csv", type: "text/csv; charset=utf-8")
      response.headers["X-Accel-Buffering"] = "no"
      self.response_body = export.each
    end

    private

    def set_collection
      @collection = current_account.collections.find(params[:collection_id])
    end

    def collection_destination
      @collection.visibility_public? ? collection_path(@collection.slug) : my_collection_path(@collection)
    end
  end
end
