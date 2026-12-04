class AddMusicbrainzReleaseIdToItems < ActiveRecord::Migration[8.1]
  def change
    add_column :items, :musicbrainz_release_id, :string, limit: 36
    add_check_constraint :items, "musicbrainz_release_id ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'",
      name: "items_valid_musicbrainz_release_id"
  end
end
