class AddGoogleSubjectToCatalogAccounts < ActiveRecord::Migration[8.1]
  def change
    add_column :catalog_accounts, :google_subject, :string
    add_index :catalog_accounts, :google_subject, unique: true
  end
end
