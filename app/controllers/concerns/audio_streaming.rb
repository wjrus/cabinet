module AudioStreaming
  private

  def stream_audio(audio_file, download: false)
    blob = audio_file&.file&.blob
    return head :not_found unless blob && AudioFile::CONTENT_TYPES.include?(blob.content_type)

    # The disk service validates the blob key before resolving it inside the storage root.
    path = blob.service.path_for(blob.key)
    return head :not_found unless File.file?(path)

    response.headers["Accept-Ranges"] = "bytes"
    if download
      response.headers["Content-Disposition"] = ActionDispatch::Http::ContentDisposition.format(
        disposition: "attachment", filename: blob.filename.to_s
      )
    end

    status, headers, body = Rack::Files.new(nil, {}, blob.content_type).serving(request, path)
    self.status = status
    response.headers.merge!(headers.except("x-cascade"))
    self.response_body = body
  rescue Errno::ENOENT
    head :not_found
  end
end
