# Cabinet project plan

Cabinet is a self-hosted catalog for multiple unrelated physical collections. Each collection has its own items, field definitions, and visibility. The Music preset supports records, discs, and tapes in one collection. Books and General presets cover other physical collections.

## Deliverables

1. **Foundation.** Initialize Git and scaffold Rails 8.1, Ruby 3.4, PostgreSQL, and server-rendered views with small Stimulus enhancements. Use a single web process with persistent database and media storage.
2. **Catalog and access.** Provide a dedicated sign-in and admin workspace. Support collection and item management, custom text fields, public descriptions, private notes, and independent collection visibility. Keep unpublished details and images behind the same access checks. Provide a read-only public catalog with search, filtering, sorting, and item pages.
3. **Photos.** Let administrators upload or take a cover photo on mobile. Automatically apply perspective correction for confident vinyl sleeve detections, with manual corner adjustment and the original file as a fallback. Support independent front and back photos. Deliver optimized cover images.
4. **Music lookup.** Offer optional MusicBrainz lookup for physical releases by artist/title, catalog number, barcode, or text read from a front-cover photo. Review candidate pressings before applying metadata or importing a tracklist. Provide camera scanning where supported and manual entry everywhere.
5. **Audio.** Keep MP3 and FLAC attachments private by default. Include an admin player and make individual files playable publicly only when explicitly enabled on a published collection. Verify byte-range playback and immediate visibility changes.
6. **Operations.** Add a Linux Docker Compose stack, reverse-proxy and TLS configuration guidance, persistent storage, health checks, backup and restore instructions, and CI. Keep production setup independent of any neighboring application.
7. **Acceptance.** Verify mixed collections, public and private boundaries, cataloging and browsing, photo and lookup workflows, and the Compose configuration. Commit working milestones and hand off a clean branch for the owner to connect to GitHub.

## First-release decisions

- Collection visibility defaults to private. One administration role manages every collection. Ownership and condition can be stored in private notes or tracked with collection-specific fields.
- One entry represents one cataloged item, so multiple copies or pressings can have separate entries even if their titles and barcodes match.
- Images are user-provided and lookup is opt-in. There is no marketplace, circulation workflow, automatic cover recognition, or dependency on a third-party API for manual cataloging.
- Production deployment and connecting the GitHub remote follow review of the local release.
