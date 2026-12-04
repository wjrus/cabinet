class ItemListing
  DEFAULT_VIEW = "grid"
  PAGE_SIZES = { "grid" => [ 24, 40 ].freeze, "list" => [ 25, 50, 100 ].freeze }.freeze
  SORTS = { "newest" => "Recently added", "title" => "Title", "creator" => "Creator", "year" => "Newest year" }.freeze

  attr_reader :query, :format, :sort, :page, :formats, :items, :view, :per_page, :total_pages

  def self.valid_page_size(value, view)
    return unless value.is_a?(Integer) || (value.is_a?(String) && value.match?(/\A[0-9]{2,3}\z/))

    size = value.to_i
    size if PAGE_SIZES.fetch(view).include?(size)
  end

  def initialize(collection, params, account: nil, private_search: false)
    @account = account
    @query = params[:q].to_s.strip.first(160)
    @format = params[:format_filter].to_s.first(160)
    @sort = SORTS.key?(params[:sort]) ? params[:sort] : "newest"
    @view = if private_search
      "list"
    elsif PAGE_SIZES.key?(params[:view])
      params[:view]
    else
      account&.collection_view || DEFAULT_VIEW
    end
    @per_page = self.class.valid_page_size(params[:per_page], view) || preferred_size(view)
    scope = collection.items
    @formats = scope.where.not(format: "").distinct.order(:format).pluck(:format)
    scope = scope.where(format: format) if format.present?
    scope = scope.matching(query, field_keys: collection.active_fields.pluck("key"), private_search: private_search)
    count = scope.count
    @total_pages = [ (count + per_page - 1) / per_page, 1 ].max
    @page = Integer(params[:page].to_s, exception: false).to_i.clamp(1, total_pages)
    @items = scope.with_attached_cover.in_display_order(sort).offset((page - 1) * per_page).limit(per_page).to_a
  end

  def list?
    view == "list"
  end

  def page_sizes
    PAGE_SIZES.fetch(view)
  end

  def page_numbers
    return (1..total_pages).to_a if total_pages <= 9

    visible = [ 1, 2, 3, page - 1, page, page + 1, total_pages - 2, total_pages - 1, total_pages ]
      .select { |number| number.between?(1, total_pages) }.uniq.sort
    visible.each_with_object([]) do |number, pages|
      previous = pages.last
      pages << (previous + 1) if previous && number - previous == 2
      pages << nil if previous && number - previous > 2
      pages << number
    end
  end

  def filter_params
    { q: query.presence, format_filter: format.presence, sort: sort }.compact
  end

  def params_for(target_page = page, view: self.view)
    size = view == self.view ? per_page : preferred_size(view)
    filter_params.merge(page: target_page, view: view, per_page: size)
  end

  private

  def preferred_size(view)
    @account&.page_size_for(view) || PAGE_SIZES.fetch(view).first
  end
end
