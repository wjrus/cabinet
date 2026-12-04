class AddCollectionPreferencesToCatalogAccounts < ActiveRecord::Migration[8.1]
  def change
    add_column :catalog_accounts, :collection_view, :string, default: "grid", null: false
    add_column :catalog_accounts, :grid_page_size, :integer, default: 24, null: false
    add_column :catalog_accounts, :list_page_size, :integer, default: 25, null: false

    add_check_constraint :catalog_accounts, "collection_view IN ('grid', 'list')", name: "catalog_accounts_valid_collection_view"
    add_check_constraint :catalog_accounts, "grid_page_size IN (24, 40)", name: "catalog_accounts_valid_grid_page_size"
    add_check_constraint :catalog_accounts, "list_page_size IN (25, 50, 100)", name: "catalog_accounts_valid_list_page_size"
  end
end
