module Admin
  class CollectionsController < BaseController
    before_action :set_collection, only: %i[show edit update destroy]

    def index
      @collections = Collection.order(:name, :id)
    end

    def show
      @listing = ItemListing.new(@collection, params, private_search: true)
    end

    def new
      @collection = Collection.new(preset: Collection.presets.key?(params[:preset]) ? params[:preset] : :general)
      @collection.field_lines = Collection::PRESET_FIELDS.fetch(@collection.preset)
    end

    def create
      @collection = Collection.new(collection_params)
      if @collection.save
        redirect_to admin_collection_path(@collection), notice: "Collection created.", status: :see_other
      else
        render :new, status: :unprocessable_entity
      end
    end

    def edit
    end

    def update
      if @collection.update(collection_params)
        redirect_to admin_collection_path(@collection), notice: "Collection updated.", status: :see_other
      else
        render :edit, status: :unprocessable_entity
      end
    end

    def destroy
      @collection.destroy!
      redirect_to admin_root_path, notice: "Collection deleted.", status: :see_other
    end

    private

    def set_collection
      @collection = Collection.find(params[:id])
    end

    def collection_params
      params.expect(collection: %i[name slug description visibility preset field_lines])
    end
  end
end
