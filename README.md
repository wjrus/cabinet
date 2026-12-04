# Cabinet

Cabinet is a self-hosted web app for cataloging physical collections such as records, CDs, cassettes, and books. Each account manages its own collections and can publish them individually. The public catalog provides search, format filters, sorting, and item pages.

## Local development

Install Ruby 3.4.13, PostgreSQL, and libvips. On macOS with Homebrew, the system packages are `postgresql@18` and `vips`. Install `tesseract` to enable text recognition from sleeve photos. Start your local PostgreSQL instance and use a development role that can create the app's databases. Use the standard `PGHOST`, `PGPORT`, and `PGUSER` settings if you need to override the local connection. Node.js is used for the browser geometry tests.

```sh
bin/setup --skip-server
```

Set `GOOGLE_CLIENT_ID` and `GOOGLE_CLIENT_SECRET` in the ignored local `.env` to let people create accounts with Google. Use the comma-separated `CABINET_ADMIN_EMAILS` setting to grant site administration to selected Gmail or Google Workspace accounts. Register `http://localhost:3000/auth/google_oauth2/callback` as an authorized redirect URI on the OAuth client. [Google OAuth documentation](https://developers.google.com/identity/protocols/oauth2/web-server)

For password sign-in without Google configured, run `bin/rails catalog:admin EMAIL=alice@example.org` and enter a password when prompted.

Start `bin/dev`, sign in, and open **My collections** to create a Vinyl, Compact Disc, Books, or General collection. Collections are private by default. On a published collection, the signed-in owner can use **Add item** directly. Custom fields and descriptions are public when a collection is published. **Private notes** are visible only to the owner. Choose System, Light, or Dark in the account menu. Cabinet saves your theme, browsing view, and page sizes to your account.

Use **Item fields** in a collection’s settings to build its custom schema. Books and General collections also support editable format choices. Custom fields support text, numbers, dates, and lists of choices. Rename or reorder fields as the collection evolves. Archive an unused field to hide it, and restore it later to recover its saved values.

## Physical music and audio

- Vinyl collections organize records by 12″, 10″, or 7″ size. Compact Disc collections organize releases by type, including albums, EPs, singles, compilations, and box sets.
- Vinyl collections include standard fields for label, catalog number, release market, pressing details, release date, disc count, playback speed, edition, matrix/runout, genres, and styles. Record the date at the precision you know, such as `1997-05`. Enter the runouts you can verify on your own copy. Cabinet stores exact Discogs and MusicBrainz release IDs separately from cover art. [Discogs identifier guidelines](https://support.discogs.com/hc/en-us/articles/360005054893-Database-Guidelines-5-Barcodes-Identifiers)

- Choose or take separate front and back cover photos. For automatic cropping, keep all four sleeve edges visible against a contrasting surface. Cabinet automatically straightens and selects vinyl sleeve photos when it detects four clear edges. Use **Adjust crop** to move corners and choose a different crop, or keep the original. Cabinet stores an optimized, metadata-stripped image.
- Enter barcodes manually or use the camera scanner. Camera scanning needs browser permission and a secure context such as HTTPS or localhost. It reads barcodes locally.
- Set `DISCOGS_TOKEN` in the server-side `.env` to enable Discogs. Enter the artist and title, then choose the pressing you own. For a vinyl item with an exact Discogs ID, select **Load Discogs pressing details** to fill the draft with available pressing metadata and the tracklist. Review the details before saving. Cabinet fills empty fields by default and keeps the exact Discogs release link when you save. [Discogs Developer Settings](https://www.discogs.com/settings/developers)
- Set `MUSICBRAINZ_CONTACT` to an operator email address or public project URL to enable MusicBrainz searches. Cabinet sends the search terms and this contact to MusicBrainz. Search by title and artist, catalog number, or barcode, choose the matching pressing, then optionally load its tracklist. You can make all edits manually. [MusicBrainz API](https://musicbrainz.org/doc/MusicBrainz_API)
- If you have no front photo, Cabinet looks for a front cover in the Cover Art Archive for the exact MusicBrainz release. A Discogs selection can use this fallback when MusicBrainz links to that pressing. Online art can be shown publicly per item when you have permission to display it. Uploaded front photos take priority. [Cover Art Archive](https://coverartarchive.org/)
- Choose **Search from cover photo** to look up a photographed sleeve. Cabinet reads printed text on its own server using Tesseract with English training data. MusicBrainz receives the extracted search terms. Results depend on readable lettering, and you choose which pressing to use. [Tesseract documentation](https://tesseract-ocr.github.io/tessdoc/Installation.html)
- Save an item before uploading an MP3 or FLAC file. Each upload can be up to 100 MiB, and starts private. In the audio settings, choose **Play on public item page** to publish that file on a public collection. The player streams the uploaded file and supports seeking. Upload a clip if you intend to share just a preview, and publish only audio you have permission to share.

## Scan vinyl sleeves on a Mac

Open a Vinyl collection under **My collections** and choose **Scan vinyl sleeves**. The workstation runs in the browser on Cabinet over HTTPS or on `localhost` during local development. Camera frames and crop adjustments stay in the browser until you save a record.

1. Mount the iPhone with its rear camera square to the sleeve. Use a matte, contrasting backing and diffuse light. Start with USB, trust the Mac if prompted, and lock the phone. Choose **Use camera**, select the iPhone under **Camera source**, and turn off Center Stage and other video effects in the Mac menu bar. [Apple Continuity Camera setup](https://support.apple.com/en-au/102546)
2. Work in stacks by size. Mark three heights on the mount and move the camera closer for 10″ and 7″ sleeves. Center each sleeve in the square guide with all four edges visible. Check the live resolution and read the small print on a saved back cover before settling on the jig distance.
3. Find the exact record by title, artist, barcode, or catalog number. The default filter shows records missing a front or back photo of your own. If the record is absent, quick-add it or import your Discogs Collection CSV before scanning the stack.
4. Capture the front, the back, or both. Check the straightened previews and adjust the crop corners as needed. You can also choose image files from disk. Save to move on while the camera stays open. Cabinet asks before replacing an uploaded photo on either side.

The Mac keyboard shortcuts are **Option-Shift-F** for front, **Option-Shift-B** for back, and **Option-Shift-S** to save.

## Import and export

- Request a **Collection** CSV from Discogs, then choose **Import Discogs CSV** in a Vinyl or Compact Disc collection. The same file can be used for both collections. Each import picks out matching copies and keeps their Discogs release IDs. Re-importing adds only missing copies. When you’re signed in, Cabinet loads available Discogs cover previews as you browse your collection. [Discogs export instructions](https://support.discogs.com/hc/en-us/articles/360007331534-How-Does-The-Collection-Feature-Work)
- When the Discogs token operator is signed in, Cabinet serves those previews and caches thumbnails in memory for up to six hours. An uploaded front cover takes priority as soon as it is saved. [Discogs API Terms](https://support.discogs.com/hc/en-us/articles/360009334593-API-Terms-of-Use)
- Choose **Export CSV** to download a collection’s item data and active custom fields. Private notes are optional. The export contains catalog data and release references, while the deployment runbook covers database and media backups.

## Checks and deployment

Run `bin/ci` for tests, Ruby lint, and dependency and application security checks.

Run the application natively with `bin/dev`. See the [deployment runbook](docs/deploy.md) for Docker Compose on a server, reverse proxy setup, backups, and recovery. See the [project plan](docs/plan.md) for the initial scope.
