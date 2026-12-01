class CreateCatalog < ActiveRecord::Migration[8.1]
  def change
    create_table :catalog_accounts do |t|
      t.string :email, null: false
      t.string :password_digest, null: false
      t.timestamps
      t.index :email, unique: true
    end

    create_table :collections do |t|
      t.string :name, null: false
      t.string :slug, null: false
      t.text :description, null: false, default: ""
      t.string :visibility, null: false, default: "private"
      t.string :preset, null: false, default: "general"
      t.jsonb :field_definitions, null: false, default: []
      t.integer :items_count, null: false, default: 0
      t.timestamps
      t.index :slug, unique: true
      t.index [ :visibility, :name ]
      t.check_constraint "visibility IN ('private', 'public')", name: "collections_valid_visibility"
      t.check_constraint "preset IN ('general', 'vinyl', 'books')", name: "collections_valid_preset"
      t.check_constraint "jsonb_typeof(field_definitions) = 'array'", name: "collections_valid_field_definitions"
    end

    create_table :items do |t|
      t.references :collection, null: false, foreign_key: true, index: false
      t.string :title, null: false
      t.string :creator, null: false, default: ""
      t.integer :year
      t.string :format, null: false, default: ""
      t.string :barcode, null: false, default: ""
      t.string :source_url, null: false, default: ""
      t.text :description, null: false, default: ""
      t.text :private_notes, null: false, default: ""
      t.text :tracklist, null: false, default: ""
      t.jsonb :field_values, null: false, default: {}
      t.timestamps
      t.index [ :collection_id, :title, :id ]
      t.index [ :collection_id, :format ]
      t.check_constraint "year BETWEEN 1 AND 9999", name: "items_valid_year"
      t.check_constraint "jsonb_typeof(field_values) = 'object'", name: "items_valid_field_values"
    end
  end
end
