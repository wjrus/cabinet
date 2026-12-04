class SplitMusicCollectionPresets < ActiveRecord::Migration[8.1]
  def up
    remove_check_constraint :collections, name: "collections_valid_preset"
    execute "UPDATE collections SET preset = 'vinyl' WHERE preset = 'music'"
    add_check_constraint :collections, "preset IN ('general', 'vinyl', 'compact_disc', 'books')", name: "collections_valid_preset"
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "Music collections used a single preset for both media"
  end
end
