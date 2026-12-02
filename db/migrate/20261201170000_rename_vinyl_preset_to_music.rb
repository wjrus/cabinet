class RenameVinylPresetToMusic < ActiveRecord::Migration[8.1]
  def up
    remove_check_constraint :collections, name: "collections_valid_preset"
    execute "UPDATE collections SET preset = 'music' WHERE preset = 'vinyl'"
    add_check_constraint :collections, "preset IN ('general', 'music', 'books')", name: "collections_valid_preset"
  end

  def down
    remove_check_constraint :collections, name: "collections_valid_preset"
    execute "UPDATE collections SET preset = 'vinyl' WHERE preset = 'music'"
    add_check_constraint :collections, "preset IN ('general', 'vinyl', 'books')", name: "collections_valid_preset"
  end
end
