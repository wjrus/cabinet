class AudioFilesController < ApplicationController
  include AudioStreaming

  before_action :no_store

  def show
    audio_file = AudioFile.published.joins(item: :collection).merge(Collection.visibility_public)
      .with_attached_file.find_by(id: params[:id])
    stream_audio(audio_file)
  end
end
