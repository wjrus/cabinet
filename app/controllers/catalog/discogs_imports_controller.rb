module Catalog
  class DiscogsImportsController < BaseController
    before_action :set_collection
    helper_method :collection_destination

    def new
    end

    def create
      file = params[:discogs_csv]
      return import_error("Choose a Discogs collection CSV file.") unless file.is_a?(ActionDispatch::Http::UploadedFile)

      counts = DiscogsCollectionImport.new(@collection).import(file.tempfile)
      redirect_to collection_destination, status: :see_other, notice: import_notice(counts)
    rescue DiscogsCollectionImport::Invalid => error
      import_error(error.message)
    end

    private

    def set_collection
      @collection = current_account.collections.music.find(params[:collection_id])
    end

    def collection_destination
      @collection.visibility_public? ? collection_path(@collection.slug) : my_collection_path(@collection)
    end

    def import_notice(counts)
      "Discogs import complete. #{counts.fetch(:created)} added, #{counts.fetch(:existing)} already in this collection, #{counts.fetch(:skipped)} skipped."
    end

    def import_error(message)
      flash.now[:alert] = message
      render :new, formats: [ :html ], status: :unprocessable_content
    end
  end
end
