module Catalog
  class SleeveScansController < BaseController
    PAGE_SIZE = 50
    PHOTO_SIDES = { cover: "front", back_cover: "back" }.freeze
    SCAN_ID = /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i

    before_action :set_collection
    rescue_from ActionController::ParameterMissing, with: :invalid_scan_params
    rescue_from ActiveRecord::RecordInvalid, with: :invalid_item
    rescue_from CoverImage::Invalid, with: :invalid_photo
    rescue_from ActiveStorage::IntegrityError, IOError, SystemCallError, with: :unavailable_storage

    def show
    end

    def items
      page = Integer(params[:page].to_s.first(6), exception: false).to_i.clamp(1, 1_000)
      results = filtered_items.includes(:cover_attachment, :back_cover_attachment)
        .in_display_order("creator").offset((page - 1) * PAGE_SIZE).limit(PAGE_SIZE + 1).to_a
      render json: { items: results.first(PAGE_SIZE).map { |item| item_data(item) }, more: results.size > PAGE_SIZE }
    end

    def create
      scan_id = params[:scan_id]
      unless scan_id.is_a?(String) && SCAN_ID.match?(scan_id)
        return render json: { error: "Start a new scan to add this item." }, status: :unprocessable_content
      end

      item = @collection.items.find_by(sleeve_scan_id: scan_id)
      return render_replay(item) if item

      attributes = params.expect(item: [ :title, :creator, :format, *PHOTO_SIDES.keys ])
      photos = prepare_photos(attributes.slice(*PHOTO_SIDES.keys))
      item = @collection.items.build(attributes.except(*PHOTO_SIDES.keys))
      item.sleeve_scan_id = scan_id
      Item.transaction { save_scan!(item, photos) }
      render json: { item: item_data(item) }, status: :created
    rescue ActiveRecord::RecordNotUnique
      item = @collection.items.find_by(sleeve_scan_id: scan_id)
      raise unless item

      render_replay(item)
    end

    def update
      item = @collection.items.find(params.expect(:item_id))
      photos = prepare_photos(params.expect(item: PHOTO_SIDES.keys))
      replacements = params.permit(replace: []).fetch(:replace, [])

      saved = item.with_lock do
        next false if photos.keys.any? { |name| item.public_send(name).attached? && !replacements.include?(PHOTO_SIDES.fetch(name)) }

        save_scan!(item, photos)
        true
      end

      if saved
        render json: { item: item_data(item) }
      else
        render json: { error: "This item already has a photo for one of these sides. Confirm which photo to replace.", item: item_data(item) }, status: :conflict
      end
    end

    private

    def set_collection
      @collection = current_account.collections.vinyl.find(params[:collection_id])
    end

    def filtered_items
      scope = @collection.items
      format = params[:format_filter]
      scope = scope.where(format:) if @collection.effective_format_choices.include?(format)
      scope = scope.where(format: "") if format == "unspecified"
      if params[:missing] == "1"
        scope = scope.left_joins(:cover_attachment, :back_cover_attachment)
        scope = scope.where.missing(:cover_attachment).or(scope.where.missing(:back_cover_attachment))
      end

      query = params[:q].to_s.strip.first(160)
      return scope if query.blank?

      matches = query.split.reduce(scope) do |relation, term|
        relation.where(<<~SQL.squish, pattern: "%#{Item.sanitize_sql_like(term)}%", term:)
          items.title ILIKE :pattern OR items.creator ILIKE :pattern OR
          items.barcode ILIKE :pattern OR items.field_values->>'catalog_number' ILIKE :pattern OR
          items.discogs_release_id = :term
        SQL
      end
      matches.or(scope.where(barcode: query))
    end

    def item_data(item)
      item.as_json(only: %i[id title creator format year barcode discogs_release_id]).merge(
        catalog_number: item.field_values["catalog_number"],
        front: item.cover.attached?,
        back: item.back_cover.attached?,
        edit_url: edit_my_collection_item_path(@collection, item)
      )
    end

    def render_replay(item)
      render json: { item: item_data(item), replayed: true }
    end

    def prepare_photos(uploads)
      photos = uploads.compact_blank.to_h.symbolize_keys
      raise CoverImage::Invalid, "Choose at least one sleeve photo." if photos.empty?

      photos.each_with_object({}) do |(name, upload), prepared|
        prepared[name] = CoverImage.prepare(upload)
      rescue CoverImage::Invalid => error
        raise CoverImage::Invalid, "The #{PHOTO_SIDES.fetch(name)} photo #{error.message}."
      end
    end

    def save_scan!(item, photos)
      raise ActiveRecord::RecordInvalid.new(item) unless item.valid?

      # Make both files available before replacing either attachment in the database.
      photos.each do |name, image|
        blob = ActiveStorage::Blob.create_and_upload!(**image)
        Item.current_transaction.after_rollback { blob.delete }
        item.public_send("#{name}=", blob)
      end
      item.save!
    end

    def invalid_scan_params
      render json: { error: "Choose an item and at least one sleeve photo." }, status: :unprocessable_content
    end

    def invalid_item(error)
      render json: { error: error.record.errors.full_messages.to_sentence }, status: :unprocessable_content
    end

    def invalid_photo(error)
      render json: { error: error.message }, status: :unprocessable_content
    end

    def unavailable_storage
      render json: { error: "The sleeve photos could not be stored. Try again." }, status: :service_unavailable
    end
  end
end
