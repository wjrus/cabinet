module Catalog
  class ItemsController < BaseController
    before_action :set_collection
    before_action :set_item, only: %i[edit update destroy]

    def new
      @item = @collection.items.build
    end

    def create
      @item = @collection.items.build
      save_item(:new, "Item added.")
    end

    def edit
    end

    def update
      save_item(:edit, "Item updated.")
    end

    def destroy
      @item.destroy!
      redirect_to my_collection_path(@collection), notice: "Item deleted.", status: :see_other
    end

    private

    def set_collection
      @collection = current_account.collections.find(params[:collection_id])
    end

    def set_item
      @item = @collection.items.find(params[:id])
    end

    def save_item(view, notice)
      attributes = params.expect(item: [
        :title, :creator, :format, :custom_format, :year, :barcode, :source_url, :description, :private_notes, :tracklist,
        :discogs_release_id, :musicbrainz_release_id, :cover_art_mbid, :public_cover_art, :cover, :back_cover, :remove_cover, :remove_back_cover,
        { field_values: @collection.active_fields.pluck("key") }
      ])
      if attributes[:format] == MusicFormat::CUSTOM && !@collection.music? && @collection.effective_format_choices.any?
        attributes[:format] = attributes[:custom_format].to_s
      end
      attributes = attributes.except(:discogs_release_id, :cover_art_mbid, :public_cover_art) unless @collection.music?
      attributes.delete(:musicbrainz_release_id) unless @collection.vinyl?
      @item.assign_attributes(attributes.except(:custom_format, :field_values, :cover, :back_cover, :remove_cover, :remove_back_cover))
      if @item.cover_art_mbid.blank? || (@item.will_save_change_to_cover_art_mbid? && !attributes.key?(:public_cover_art))
        @item.public_cover_art = false
      end
      if (values = attributes[:field_values])
        @item.field_values = @item.field_values.merge(values.to_h.transform_values { |value| value.to_s.strip })
      end
      media_valid = update_cover(:cover, attributes) & update_cover(:back_cover, attributes)
      if media_valid && @item.save
        redirect_to edit_my_collection_item_path(@collection, @item), notice: notice, status: :see_other
      else
        render view, formats: [ :html ], status: :unprocessable_content
      end
    end

    def update_cover(name, attributes)
      upload = attributes[name]
      if upload.present?
        @item.public_send("#{name}=", CoverImage.prepare(upload))
      elsif attributes[:"remove_#{name}"] == "1"
        @item.public_send("#{name}=", nil)
      end
      true
    rescue CoverImage::Invalid => error
      @item.errors.add(name, error.message)
      false
    end
  end
end
