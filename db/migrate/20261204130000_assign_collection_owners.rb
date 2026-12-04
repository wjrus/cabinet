class AssignCollectionOwners < ActiveRecord::Migration[8.1]
  def up
    add_reference :collections, :owner, foreign_key: { to_table: :catalog_accounts }

    if select_value("SELECT EXISTS (SELECT 1 FROM collections)")
      owner_id = legacy_owner_id
      raise ActiveRecord::MigrationError, "Set CABINET_ADMIN_EMAILS to the existing owner before migrating collections." unless owner_id

      execute "UPDATE collections SET owner_id = #{Integer(owner_id)}"
    end

    change_column_null :collections, :owner_id, false
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "Dropping collection ownership would make private collections accessible to other accounts."
  end

  private
    def legacy_owner_id
      accounts = select_rows("SELECT id, email FROM catalog_accounts")
      return accounts.first.first if accounts.one?

      allowed_emails = ENV.fetch("CABINET_ADMIN_EMAILS", "").split(",").map { |email| email.strip.downcase }
      allowed_accounts = accounts.select { |_id, email| allowed_emails.include?(email.downcase) }
      allowed_accounts.first.first if allowed_accounts.one?
    end
end
