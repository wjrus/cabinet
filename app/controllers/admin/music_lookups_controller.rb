module Admin
  class MusicLookupsController < BaseController
    def create
      fields = params.expect(music_lookup: [ :title, :creator, :catalog_number, :barcode, :release_id ])
      provider = MusicBrainz.new
      if fields.key?(:release_id)
        render json: { tracklist: provider.tracklist(release_id: fields[:release_id]) }
      else
        render json: provider.search(**fields.to_h.symbolize_keys)
      end
    rescue MusicBrainz::InvalidQuery => error
      render json: { error: error.message }, status: :unprocessable_content
    rescue MusicBrainz::NotConfigured
      render json: { error: "MusicBrainz lookup is unavailable until a contact is configured." }, status: :service_unavailable
    rescue MusicBrainz::Busy
      response.headers["Retry-After"] = "2"
      render json: { error: "MusicBrainz is busy. Try again in a moment." }, status: :too_many_requests
    rescue MusicBrainz::Unavailable
      render json: { error: "MusicBrainz could not be reached. You can still enter the details manually." }, status: :bad_gateway
    end
  end
end
