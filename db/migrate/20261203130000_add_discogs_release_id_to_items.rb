class AddDiscogsReleaseIdToItems < ActiveRecord::Migration[8.1]
  def change
    add_column :items, :discogs_release_id, :string, limit: 20
    add_check_constraint :items, "discogs_release_id ~ '^[1-9][0-9]*$'", name: "items_valid_discogs_release_id"
  end
end
