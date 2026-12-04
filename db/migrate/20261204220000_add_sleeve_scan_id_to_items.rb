class AddSleeveScanIdToItems < ActiveRecord::Migration[8.1]
  def change
    add_column :items, :sleeve_scan_id, :uuid
    add_index :items, %i[collection_id sleeve_scan_id], unique: true, where: "sleeve_scan_id IS NOT NULL"
  end
end
