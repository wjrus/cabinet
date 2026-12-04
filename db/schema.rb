# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_05_120000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "audio_files", force: :cascade do |t|
    t.bigint "item_id", null: false
    t.string "label", limit: 160, null: false
    t.boolean "public_playback", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["item_id"], name: "index_audio_files_on_item_id"
  end

  create_table "catalog_accounts", force: :cascade do |t|
    t.string "email", null: false
    t.string "password_digest", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "google_subject"
    t.string "display_name", limit: 120
    t.string "google_avatar_url", limit: 2048
    t.string "theme", default: "system", null: false
    t.boolean "google_managed_email", default: false, null: false
    t.string "collection_view", default: "grid", null: false
    t.integer "grid_page_size", default: 24, null: false
    t.integer "list_page_size", default: 25, null: false
    t.index ["email"], name: "index_catalog_accounts_on_email", unique: true
    t.index ["google_subject"], name: "index_catalog_accounts_on_google_subject", unique: true
    t.check_constraint "NOT google_managed_email OR google_subject IS NOT NULL", name: "catalog_accounts_managed_email_requires_subject"
    t.check_constraint "collection_view::text = ANY (ARRAY['grid'::character varying, 'list'::character varying]::text[])", name: "catalog_accounts_valid_collection_view"
    t.check_constraint "grid_page_size = ANY (ARRAY[24, 40])", name: "catalog_accounts_valid_grid_page_size"
    t.check_constraint "list_page_size = ANY (ARRAY[25, 50, 100])", name: "catalog_accounts_valid_list_page_size"
    t.check_constraint "theme::text = ANY (ARRAY['system'::character varying, 'light'::character varying, 'dark'::character varying]::text[])", name: "catalog_accounts_valid_theme"
  end

  create_table "collections", force: :cascade do |t|
    t.string "name", null: false
    t.string "slug", null: false
    t.text "description", default: "", null: false
    t.string "visibility", default: "private", null: false
    t.string "preset", default: "general", null: false
    t.jsonb "field_definitions", default: [], null: false
    t.integer "items_count", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "format_choices"
    t.bigint "owner_id", null: false
    t.index ["owner_id"], name: "index_collections_on_owner_id"
    t.index ["slug"], name: "index_collections_on_slug", unique: true
    t.index ["visibility", "name"], name: "index_collections_on_visibility_and_name"
    t.check_constraint "jsonb_typeof(field_definitions) = 'array'::text", name: "collections_valid_field_definitions"
    t.check_constraint "jsonb_typeof(format_choices) = 'array'::text", name: "collections_valid_format_choices"
    t.check_constraint "preset::text = ANY (ARRAY['general'::character varying, 'vinyl'::character varying, 'compact_disc'::character varying, 'books'::character varying]::text[])", name: "collections_valid_preset"
    t.check_constraint "visibility::text = ANY (ARRAY['private'::character varying::text, 'public'::character varying::text])", name: "collections_valid_visibility"
  end

  create_table "items", force: :cascade do |t|
    t.bigint "collection_id", null: false
    t.string "title", null: false
    t.string "creator", default: "", null: false
    t.integer "year"
    t.string "format", default: "", null: false
    t.string "barcode", default: "", null: false
    t.string "source_url", default: "", null: false
    t.text "description", default: "", null: false
    t.text "private_notes", default: "", null: false
    t.text "tracklist", default: "", null: false
    t.jsonb "field_values", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "discogs_release_id", limit: 20
    t.string "cover_art_mbid", limit: 36
    t.boolean "public_cover_art", default: false, null: false
    t.uuid "sleeve_scan_id"
    t.string "musicbrainz_release_id", limit: 36
    t.index ["collection_id", "format"], name: "index_items_on_collection_id_and_format"
    t.index ["collection_id", "sleeve_scan_id"], name: "index_items_on_collection_id_and_sleeve_scan_id", unique: true, where: "(sleeve_scan_id IS NOT NULL)"
    t.index ["collection_id", "title", "id"], name: "index_items_on_collection_id_and_title_and_id"
    t.check_constraint "NOT public_cover_art OR cover_art_mbid IS NOT NULL", name: "items_public_cover_art_requires_mbid"
    t.check_constraint "cover_art_mbid::text ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'::text", name: "items_valid_cover_art_mbid"
    t.check_constraint "discogs_release_id::text ~ '^[1-9][0-9]*$'::text", name: "items_valid_discogs_release_id"
    t.check_constraint "jsonb_typeof(field_values) = 'object'::text", name: "items_valid_field_values"
    t.check_constraint "musicbrainz_release_id::text ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'::text", name: "items_valid_musicbrainz_release_id"
    t.check_constraint "year >= 1 AND year <= 9999", name: "items_valid_year"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "audio_files", "items"
  add_foreign_key "collections", "catalog_accounts", column: "owner_id"
  add_foreign_key "items", "collections"
end
