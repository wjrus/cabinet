module ApplicationHelper
  PRESET_LABELS = { "vinyl" => "Vinyl", "compact_disc" => "Compact Disc", "books" => "Books", "general" => "General" }.freeze

  def preset_label(collection)
    PRESET_LABELS.fetch(collection.preset)
  end

  def collection_format_label(collection)
    return "Record size" if collection.vinyl?
    return "Release type" if collection.compact_disc?

    "Format"
  end

  def collection_format_options(collection, selected)
    options = collection.effective_format_choices.map { |choice| format_option(choice) }
    options << [ "Other physical format", MusicFormat::CUSTOM ] unless collection.music?
    options_for_select(options, selected)
  end

  def use_title(title)
    content_for :title, title
  end

  def cover_thumbnail(item, collection: nil, discogs_preview: false, alt: "")
    if item.cover.attached?
      image_tag cover_asset_path(item, size: :thumb), alt: "", loading: "lazy", decoding: "async"
    elsif (url = cover_art_url(item, collection))
      image_tag url, alt: "", loading: "lazy", decoding: "async", referrerpolicy: "no-referrer"
    else
      placeholder = tag.span(item.title.first.to_s.upcase, class: "cover-placeholder", aria: { hidden: true },
        data: ({ discogs_cover_target: "placeholder" } if discogs_preview))
      return placeholder unless discogs_preview

      safe_join([ placeholder, tag.img(alt: alt, hidden: true, decoding: "async", referrerpolicy: "no-referrer",
        data: { discogs_cover_target: "image" }) ])
    end
  end

  def cover_art_url(item, collection)
    if item.public_cover_art? || (collection && current_account&.id == collection.owner_id)
      CoverArtArchive.image_url(item.cover_art_mbid)
    end
  end

  def discogs_cover_preview_data(item, collection)
    return unless current_account&.id == collection.owner_id && collection.music? && item.discogs_cover_preview? && Discogs.configured?

    cached_source = DiscogsCoverCache.cached_url(item.discogs_release_id)
    if cached_source && discogs_cover_proxy_enabled?
      cached_source = image_my_collection_item_discogs_cover_path(collection, item)
    end

    { controller: "discogs-cover", action: "turbo:before-cache@document->discogs-cover#beforeCache",
      discogs_cover_url_value: my_collection_item_discogs_cover_path(collection, item),
      discogs_cover_cached_source_value: cached_source }
  end

  def discogs_release_url(item)
    "#{Discogs::RELEASE_URL}/#{item.discogs_release_id}"
  end

  def musicbrainz_source(items)
    items.lazy.map(&:source_link).find do |url|
      %w[musicbrainz.org www.musicbrainz.org].include?(url&.host&.downcase)
    end
  end

  private

  def format_option(choice)
    [ choice, choice, { data: { musicbrainz_formats: MusicFormat::MUSICBRAINZ_BY_CHOICE[choice] } } ]
  end
end
