module ApplicationHelper
  PRESET_LABELS = { "vinyl" => "Vinyl", "books" => "Books", "general" => "General" }.freeze

  def preset_label(collection)
    PRESET_LABELS.fetch(collection.preset)
  end

  def use_title(title)
    content_for :title, title
  end

  def cover_thumbnail(item)
    if item.cover.attached?
      image_tag cover_asset_path(item, size: :thumb), alt: "", loading: "lazy", decoding: "async"
    else
      content_tag :span, item.title.first.to_s.upcase, class: "cover-placeholder", aria: { hidden: true }
    end
  end
end
