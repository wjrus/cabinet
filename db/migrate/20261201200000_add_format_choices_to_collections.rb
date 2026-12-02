class AddFormatChoicesToCollections < ActiveRecord::Migration[8.1]
  def change
    add_column :collections, :format_choices, :jsonb
    add_check_constraint :collections, "jsonb_typeof(format_choices) = 'array'", name: "collections_valid_format_choices"
  end
end
