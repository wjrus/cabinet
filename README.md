# Cabinet

Cabinet is a self-hosted web app for cataloging physical collections such as records, CDs, cassettes, and books. Collections can have different fields and can be published independently. The admin workspace handles cataloging. The public catalog provides search, format filters, sorting, and item pages.

## Local development

Install Ruby 3.4.13, PostgreSQL, and libvips. On macOS with Homebrew, the system packages are `postgresql@18` and `vips`. Install `tesseract` to enable text recognition from sleeve photos. Start your local PostgreSQL instance and use a development role that can create the app's databases. Use the standard `PGHOST`, `PGPORT`, and `PGUSER` settings if you need to override the local connection. Node.js is used for the browser geometry tests.

```sh
bin/setup --skip-server
```

For Google administrator sign-in, set `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET`, and `CABINET_ADMIN_EMAILS` in the ignored local `.env`. List allowed Gmail or Google Workspace email addresses in `CABINET_ADMIN_EMAILS`, separated by commas. Register `http://localhost:3000/auth/google_oauth2/callback` as an authorized redirect URI on the Google OAuth web client. [Google OAuth documentation](https://developers.google.com/identity/protocols/oauth2/web-server)

For password sign-in without Google configured, run `bin/rails catalog:admin EMAIL=alice@example.org` and enter a password when prompted.

Start `bin/dev`, then sign in at [localhost:3000/admin](http://localhost:3000/admin). Create a Vinyl, Compact Disc, Books, or General collection. On a published collection, the signed-in owner can use **Add item** directly. The public page only lists collections you publish. Custom fields and descriptions are public when a collection is published. The separate **Private notes** field stays in admin.

Use **Item fields** in a collection’s settings to build its custom schema. Books and General collections also support editable format choices. Custom fields support text, numbers, dates, and lists of choices. Rename or reorder fields as the collection evolves. Archive an unused field to hide it, and restore it later to recover its saved values.

## Physical music and audio

- Vinyl collections organize records by 12″, 10″, or 7″ size. Compact Disc collections organize releases by type, including albums, EPs, singles, compilations, and box sets.

- Choose or take separate front and back cover photos. For automatic cropping, keep all four sleeve edges visible against a contrasting surface. Cabinet automatically straightens and selects vinyl sleeve photos when it detects four clear edges. Use **Adjust crop** to move corners and choose a different crop, or keep the original. Cabinet stores an optimized, metadata-stripped image.
- Enter barcodes manually or use the camera scanner. Camera scanning needs browser permission and a secure context such as HTTPS or localhost. It reads barcodes locally.
- Set `DISCOGS_TOKEN` in the server-side `.env` to enable Discogs. Enter the artist and title, then choose the pressing you own. Cabinet fills out a draft for you to review and keeps the exact Discogs release link when you save. [Discogs Developer Settings](https://www.discogs.com/settings/developers)
- Set `MUSICBRAINZ_CONTACT` to an operator email address or public project URL to enable MusicBrainz searches. Cabinet sends the search terms and this contact to MusicBrainz. Search by title and artist, catalog number, or barcode, choose the matching pressing, then optionally load its tracklist. You can make all edits manually. [MusicBrainz API](https://musicbrainz.org/doc/MusicBrainz_API)
- If you have no front photo, Cabinet looks for a front cover in the Cover Art Archive for the exact MusicBrainz release. A Discogs selection can use this fallback when MusicBrainz links to that pressing. Online art can be shown publicly per item when you have permission to display it. Uploaded front photos take priority. [Cover Art Archive](https://coverartarchive.org/)
- Choose **Search from cover photo** to look up a photographed sleeve. Cabinet reads printed text on its own server using Tesseract with English training data. MusicBrainz receives the extracted search terms. Results depend on readable lettering, and you choose which pressing to use. [Tesseract documentation](https://tesseract-ocr.github.io/tessdoc/Installation.html)
- Save an item before uploading an MP3 or FLAC file. Each upload can be up to 100 MiB, and starts private. In the audio settings, choose **Play on public item page** to publish that file on a public collection. The player streams the uploaded file and supports seeking. Upload a clip if you intend to share just a preview, and publish only audio you have permission to share.

## Import and export

- Request a **Collection** CSV from Discogs, then choose **Import Discogs CSV** in a Vinyl or Compact Disc collection. The same file can be used for both collections. Each import picks out matching copies and keeps their Discogs release IDs. Re-importing adds only missing copies. [Discogs export instructions](https://support.discogs.com/hc/en-us/articles/360007331534-How-Does-The-Collection-Feature-Work)
- Choose **Export CSV** to download a collection’s item data and active custom fields. Private notes are optional. The export contains catalog data and release references, while the deployment runbook covers database and media backups.

## Checks and deployment

Run `bin/ci` for tests, Ruby lint, and dependency and application security checks.

Run the application natively with `bin/dev`. See the [deployment runbook](docs/deploy.md) for Docker Compose on a server, reverse proxy setup, backups, and recovery. See the [project plan](docs/plan.md) for the initial scope.
