module ApplicationHelper
  PRESET_LABELS = { "music" => "Music", "books" => "Books", "general" => "General" }.freeze

  def preset_label(collection)
    PRESET_LABELS.fetch(collection.preset)
  end

  def collection_format_options(choices, selected)
    options = if choices == MusicFormat::MUSICBRAINZ_BY_CHOICE.keys
      groups = MusicFormat::GROUPS.map { |group, formats| [ group, formats.keys.map { |choice| format_option(choice) } ] }
      grouped_options_for_select(groups, selected)
    else
      options_for_select(choices.map { |choice| format_option(choice) }, selected)
    end
    safe_join([
      options,
      options_for_select([ [ "Other physical format", MusicFormat::CUSTOM ] ], selected)
    ])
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
    [ choice, choice, { data: {
      musicbrainz_formats: MusicFormat::MUSICBRAINZ_BY_CHOICE[choice],
      vinyl_sleeve: (true if MusicFormat.vinyl_sleeve?(choice))
    } } ]
  end
end
