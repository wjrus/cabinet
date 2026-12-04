class AddCoverArtReferenceToItems < ActiveRecord::Migration[8.1]
  def change
    add_column :items, :cover_art_mbid, :string, limit: 36
    add_column :items, :public_cover_art, :boolean, default: false, null: false
    add_check_constraint :items, "cover_art_mbid ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'",
      name: "items_valid_cover_art_mbid"
    add_check_constraint :items, "NOT public_cover_art OR cover_art_mbid IS NOT NULL", name: "items_public_cover_art_requires_mbid"
  end
end
