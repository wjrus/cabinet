module Catalog
  class CollectionsController < BaseController
    before_action :set_collection, only: %i[show edit update destroy]

    def index
      @collections = current_account.collections.order(:name, :id)
    end

    def show
      @listing = ItemListing.new(@collection, params, account: current_account, private_search: true)
    end

    def new
      preset = params[:preset]
      @collection = current_account.collections.build(preset: preset) if Collection.presets.key?(preset)
    end

    def create
      @collection = current_account.collections.build(collection_params)
      if @collection.save
        redirect_to my_collection_path(@collection), notice: "Collection created.", status: :see_other
      else
        render :new, formats: [ :html ], status: :unprocessable_content
      end
    rescue ActiveRecord::RecordNotUnique
      @collection.errors.add(:slug, :taken)
      render :new, formats: [ :html ], status: :unprocessable_content
    end

    def edit
    end

    def update
      attributes = collection_params.except(:preset)
      if @collection.with_lock { @collection.update(attributes) }
        redirect_to my_collection_path(@collection), notice: "Collection updated.", status: :see_other
      else
        render :edit, formats: [ :html ], status: :unprocessable_content
      end
    end

    def destroy
      @collection.destroy!
      redirect_to my_collections_path, notice: "Collection deleted.", status: :see_other
    end

    private

    def set_collection
      @collection = current_account.collections.find(params[:id])
    end

    def collection_params
      attributes = params.expect(collection: [
        :name, :slug, :description, :visibility, :preset, :schema_fields_present,
        { schema_fields: [ [ :key, :label, :kind, :archived, :options ] ], format_choices: [] }
      ])
      attributes[:schema_fields] ||= [] if attributes.delete(:schema_fields_present) == "1"
      attributes
    end
  end
end
