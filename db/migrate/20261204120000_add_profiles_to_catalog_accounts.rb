class AddProfilesToCatalogAccounts < ActiveRecord::Migration[8.1]
  def change
    add_column :catalog_accounts, :display_name, :string, limit: 120
    add_column :catalog_accounts, :google_avatar_url, :string, limit: 2_048
    add_column :catalog_accounts, :theme, :string, default: "system", null: false
    add_column :catalog_accounts, :google_managed_email, :boolean, default: false, null: false
    add_check_constraint :catalog_accounts, "theme IN ('system', 'light', 'dark')", name: "catalog_accounts_valid_theme"
    add_check_constraint :catalog_accounts, "NOT google_managed_email OR google_subject IS NOT NULL",
      name: "catalog_accounts_managed_email_requires_subject"
  end
end
