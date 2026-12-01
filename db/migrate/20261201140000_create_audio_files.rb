class CreateAudioFiles < ActiveRecord::Migration[8.1]
  def change
    create_table :audio_files do |t|
      t.references :item, null: false, foreign_key: true
      t.string :label, null: false, limit: 160
      t.boolean :public_playback, null: false, default: false
      t.timestamps
    end
  end
end
