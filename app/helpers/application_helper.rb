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

  def cover_thumbnail(item)
    if item.cover.attached?
      image_tag cover_asset_path(item, size: :thumb), alt: "", loading: "lazy", decoding: "async"
    elsif (url = public_cover_art_url(item))
      image_tag url, alt: "", loading: "lazy", decoding: "async", referrerpolicy: "no-referrer"
    else
      content_tag :span, item.title.first.to_s.upcase, class: "cover-placeholder", aria: { hidden: true }
    end
  end

  def public_cover_art_url(item)
    CoverArtArchive.image_url(item.cover_art_mbid) if item.public_cover_art?
  end

  private

  def format_option(choice)
    [ choice, choice, { data: { musicbrainz_formats: MusicFormat::MUSICBRAINZ_BY_CHOICE[choice] } } ]
  end
end
