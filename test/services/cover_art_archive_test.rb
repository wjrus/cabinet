require "test_helper"

class CoverArtArchiveTest < ActiveSupport::TestCase
  RELEASE_ID = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1"
  OTHER_RELEASE_ID = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2"

  class TestMusicBrainz
    attr_reader :discogs_id

    def initialize(release_id)
      @release_id = release_id
    end

    def release_id_for_discogs(discogs_id:)
      @discogs_id = discogs_id
      @release_id
    end
  end

  class TestArchive < CoverArtArchive
    attr_reader :requests

    def initialize(*responses, music_brainz: TestMusicBrainz.new(nil))
      super(music_brainz: music_brainz)
      @responses = responses
      @requests = []
    end

    private
      def fetch(uri)
        @requests << uri.to_s
        @responses.shift || flunk_unexpected_request(uri)
      end

      def flunk_unexpected_request(uri)
        raise "Unexpected request for #{uri}"
      end
  end

  test "accepts an approved thumbnail for the exact release and builds a canonical URL" do
    service = TestArchive.new(listing_response)

    assert_equal RELEASE_ID, service.resolve(musicbrainz_id: RELEASE_ID.upcase)
    assert_equal [ "https://coverartarchive.org/release/#{RELEASE_ID}" ], service.requests
    assert_equal "https://coverartarchive.org/release/#{RELEASE_ID}/front-250", CoverArtArchive.image_url(RELEASE_ID.upcase)
    assert_nil CoverArtArchive.image_url("https://example.org/cover.png")
  end

  test "resolves artwork through the exact Discogs pressing match" do
    music_brainz = TestMusicBrainz.new(RELEASE_ID)
    service = TestArchive.new(listing_response, music_brainz: music_brainz)

    assert_equal RELEASE_ID, service.resolve(discogs_id: "9876543210")
    assert_equal "9876543210", music_brainz.discogs_id
  end

  test "skips missing, conflicting, or invalid release identifiers" do
    music_brainz = TestMusicBrainz.new(nil)
    service = TestArchive.new(music_brainz: music_brainz)

    assert_nil service.resolve(musicbrainz_id: "../front-250")
    assert_nil service.resolve(discogs_id: "https://www.discogs.com/release/9876543210")
    assert_nil music_brainz.discogs_id
    assert_nil service.resolve(discogs_id: "9876543210")
    assert_empty service.requests

    conflicting = TestArchive.new(music_brainz: TestMusicBrainz.new(OTHER_RELEASE_ID))
    assert_nil conflicting.resolve(musicbrainz_id: RELEASE_ID, discogs_id: "9876543210")
    assert_empty conflicting.requests
  end

  test "skips back artwork, unapproved front artwork, missing thumbnails and a different release listing" do
    responses = [
      listing_response(images: [ front_image.merge("front" => false) ]),
      listing_response(images: [ front_image.merge("approved" => false), front_image ]),
      listing_response(images: [ front_image.merge("thumbnails" => {}) ]),
      listing_response(id: OTHER_RELEASE_ID)
    ]

    responses.each do |response|
      assert_nil TestArchive.new(response).resolve(musicbrainz_id: RELEASE_ID)
    end
  end

  test "permits only HTTPS Archive redirects for the same release metadata" do
    archive = "https://archive.org/download/mbid-#{RELEASE_ID}/index.json"
    cdn = "https://storage.archive.org/0/items/mbid-#{RELEASE_ID}/index.json"
    service = TestArchive.new([ archive, nil ], [ cdn, nil ], listing_response)

    assert_equal RELEASE_ID, service.resolve(musicbrainz_id: RELEASE_ID)
    assert_equal [ "https://coverartarchive.org/release/#{RELEASE_ID}", archive, cdn ], service.requests

    wrong_targets = [
      archive.sub("https:", "http:"),
      archive.sub("archive.org", "archive.org.example.org"),
      archive.sub("archive.org", "name@archive.org"),
      archive.sub("archive.org", "archive.org:444"),
      archive.sub(RELEASE_ID, OTHER_RELEASE_ID),
      cdn.sub("index.json", "cover.jpg"),
      "#{archive}?download=1"
    ]
    wrong_targets.each do |location|
      invalid = TestArchive.new([ location, nil ])
      assert_nil invalid.resolve(musicbrainz_id: RELEASE_ID)
      assert_equal 1, invalid.requests.length
    end
  end

  test "stops redirects after two hops and handles malformed or missing artwork metadata" do
    archive = "https://archive.org/download/mbid-#{RELEASE_ID}/index.json"
    redirect = [ archive, nil ]
    service = TestArchive.new(redirect, redirect, redirect)
    assert_nil service.resolve(musicbrainz_id: RELEASE_ID)
    assert_equal 3, service.requests.length

    assert_nil TestArchive.new([ nil, "{invalid" ]).resolve(musicbrainz_id: RELEASE_ID)
    assert_nil TestArchive.new([ nil, nil ]).resolve(musicbrainz_id: RELEASE_ID)
  end

  private
    def listing_response(id: RELEASE_ID, images: [ front_image ])
      [ nil, JSON.generate("release" => "https://musicbrainz.org/release/#{id}", "images" => images) ]
    end

    def front_image
      { "front" => true, "approved" => true, "thumbnails" => { "250" => "https://example.org/front-thumbnail.jpg" } }
    end
end
