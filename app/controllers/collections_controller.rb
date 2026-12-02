class CollectionsController < ApplicationController
  def index
    @collections = Collection.visibility_public.order(:name, :id).load
    @cover_ids_by_collection = public_collection_covers
    cover_sets = @collections.map { |collection| @cover_ids_by_collection.fetch(collection.id, []) }
    @hero_cover_ids = (cover_sets.filter_map(&:first) + cover_sets.flatten(1)).uniq.first(3)
  end

  def show
    @collection = Collection.visibility_public.find_by!(slug: params[:slug])
    @listing = ItemListing.new(@collection, params)
  end

  private
    def public_collection_covers
      return {} if @collections.empty?

      # Take a few photos per collection in indexed title order without loading items or blobs.
      Collection.visibility_public.joins(<<~SQL.squish)
        JOIN LATERAL (
          SELECT items.id, items.title
          FROM items
          WHERE items.collection_id = collections.id
            AND EXISTS (
              SELECT 1 FROM active_storage_attachments
              WHERE active_storage_attachments.record_type = 'Item'
                AND active_storage_attachments.record_id = items.id
                AND active_storage_attachments.name = 'cover'
            )
          ORDER BY items.title, items.id
          LIMIT 3
        ) AS featured_cover ON TRUE
      SQL
        .order("collections.id", "featured_cover.title", "featured_cover.id")
        .pluck("collections.id", "featured_cover.id")
        .group_by(&:first).transform_values { |matches| matches.map(&:last) }
    end
end
