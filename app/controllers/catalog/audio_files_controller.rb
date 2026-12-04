module Catalog
  class AudioFilesController < BaseController
    include AudioStreaming

    before_action :set_item
    before_action :set_audio_file, except: :create

    def show
      stream_audio(@audio_file)
    end

    def download
      stream_audio(@audio_file, download: true)
    end

    def create
      attributes = params.expect(audio_file: %i[label file])
      audio_file = @item.audio_files.build(label: attributes[:label])
      if audio_file.attach_upload(attributes[:file]) && audio_file.save
        redirect_to edit_item_path, notice: "Audio uploaded privately.", status: :see_other
      else
        redirect_to edit_item_path, alert: audio_file.errors.full_messages.to_sentence, status: :see_other
      end
    end

    def update
      if @audio_file.update(params.expect(audio_file: %i[label public_playback]))
        redirect_to edit_item_path, notice: "Audio settings saved.", status: :see_other
      else
        redirect_to edit_item_path, alert: @audio_file.errors.full_messages.to_sentence, status: :see_other
      end
    end

    def destroy
      @audio_file.destroy!
      redirect_to edit_item_path, notice: "Audio removed.", status: :see_other
    end

    private

    def set_item
      @collection = current_account.collections.find(params[:collection_id])
      @item = @collection.items.find(params[:item_id])
    end

    def set_audio_file
      @audio_file = @item.audio_files.with_attached_file.find(params[:id])
    end

    def edit_item_path
      edit_my_collection_item_path(@collection, @item, anchor: "audio")
    end
  end
end
