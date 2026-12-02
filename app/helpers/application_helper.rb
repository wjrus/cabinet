module ApplicationHelper
  PRESET_LABELS = { "music" => "Music", "books" => "Books", "general" => "General" }.freeze

  def preset_label(collection)
    PRESET_LABELS.fetch(collection.preset)
  end

  def music_format_options(format)
    selected = MusicFormat.custom?(format) ? MusicFormat::CUSTOM : format
    groups = MusicFormat::GROUPS.map do |group, choices|
      options = choices.map do |choice, musicbrainz_formats|
        [ choice, choice, { data: { musicbrainz_formats: musicbrainz_formats, vinyl_sleeve: (true if MusicFormat.vinyl_sleeve?(choice)) } } ]
      end
      [ group, options ]
    end
    safe_join([
      grouped_options_for_select(groups, selected),
      options_for_select([ [ "Other physical format", MusicFormat::CUSTOM ] ], selected)
    ])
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
