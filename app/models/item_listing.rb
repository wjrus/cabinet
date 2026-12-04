class ItemListing
  PER_PAGE = 24
  SORTS = { "newest" => "Recently added", "title" => "Title", "creator" => "Creator", "year" => "Newest year" }.freeze

  attr_reader :query, :format, :sort, :page, :formats, :items, :more, :view

  def initialize(collection, params, private_search: false)
    @query = params[:q].to_s.strip.first(160)
    @format = params[:format_filter].to_s.first(160)
    @sort = SORTS.key?(params[:sort]) ? params[:sort] : "newest"
    @page = Integer(params[:page].to_s, exception: false).to_i.clamp(1, 10_000)
    @view = params[:view] == "list" ? "list" : "grid"
    scope = collection.items
    @formats = scope.where.not(format: "").distinct.order(:format).pluck(:format)
    scope = scope.where(format: format) if format.present?
    results = scope.matching(query, field_keys: collection.active_fields.pluck("key"), private_search: private_search)
      .with_attached_cover.in_display_order(sort).offset((page - 1) * PER_PAGE).limit(PER_PAGE + 1).to_a
    @more = results.length > PER_PAGE
    @items = results.first(PER_PAGE)
  end

  def list?
    view == "list"
  end

  def params_for(target_page = page, view: self.view)
    { q: query.presence, format_filter: format.presence, sort: sort, page: target_page,
      view: ("list" if view == "list") }.compact
  end
end
