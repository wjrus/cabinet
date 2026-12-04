# Deploy the catalog

Use a Git checkout on a server with `flock`, Docker Engine, Docker Compose v2 with `up --wait` support, and an HTTPS reverse proxy. The Compose stack runs Rails and a dedicated PostgreSQL 18 instance. The web service binds to host loopback, and PostgreSQL is reachable only on the Compose network. A Rails database role owns the catalog database and runs its migrations. The cluster administrator is separate.

## First install

Clone Cabinet on the server and keep the checkout on `main`.

```sh
git clone --branch main https://github.com/wjrus/cabinet.git cabinet
cd cabinet
```

Choose a dedicated HTTPS hostname and an available loopback port. From the application directory, generate `.env` with three independent secrets. The example below refuses to overwrite an existing `.env`.

```sh
(
  set -euC
  umask 077
  catalog_secret=$(openssl rand -hex 64)
  catalog_password=$(openssl rand -hex 32)
  postgres_password=$(openssl rand -hex 32)
  {
    printf '%s\n' 'APP_HOST=catalog.example.org' 'APP_PORT=3030'
    printf 'SECRET_KEY_BASE=%s\n' "$catalog_secret"
    printf 'CATALOG_DB_PASSWORD=%s\n' "$catalog_password"
    printf 'POSTGRES_PASSWORD=%s\n' "$postgres_password"
  } > .env
)
```

Set `APP_HOST` to the actual hostname without a scheme or port. To enable MusicBrainz lookup, add `MUSICBRAINZ_CONTACT` with an operator email address or public project URL. MusicBrainz receives this value in the request's User-Agent. Keep `.env` in a private, backed-up location and preserve `SECRET_KEY_BASE` across releases. The PostgreSQL passwords in `.env` initialize a fresh volume. Rotating either password on an existing volume requires updating the corresponding database role and then recreating the affected services with the new settings.

To enable Discogs release lookup, create a personal access token and set `DISCOGS_TOKEN` in the server’s private `.env`. Cabinet sends the token only from the server. [Discogs Developer Settings](https://www.discogs.com/settings/developers)

### Administrator sign-in

To enable Google sign-in, set `GOOGLE_CLIENT_ID` and `GOOGLE_CLIENT_SECRET` in the server's `.env`. Set `CABINET_ADMIN_EMAILS` to the comma-separated Gmail or Google Workspace addresses allowed to administer the site. Register `https://catalog.example.org/auth/google_oauth2/callback` as an authorized redirect URI on the Google OAuth web client, replacing the example hostname with `APP_HOST`. The URI must match exactly. [Google OAuth documentation](https://developers.google.com/identity/protocols/oauth2/web-server)

### Start the services

```sh
./scripts/deploy
```

The script uses the application's `compose.yaml`, so you can also call it by absolute path. It fetches `main` from `origin`, validates Compose configuration quietly, builds the Rails image using current base images, and waits up to three minutes for the Rails and PostgreSQL health checks.

The Rails service prepares the database on startup. Keep one Rails service instance and allow it to finish startup before routing traffic to it. With Google configured, use **Sign in with Google** and open **My collections**. For password sign-in without Google configured, run `docker compose exec app bin/rails catalog:admin EMAIL=alice@example.org` and enter the password at the prompt. The same command resets an existing local administrator's password.

## Reverse proxy

Configure the public hostname and TLS certificate in the host's existing proxy. For Nginx, put this location inside the HTTPS virtual host. Use the same port as `APP_PORT`. Configure a separate HTTP listener to redirect to HTTPS. The application expects the proxy to terminate TLS and supply the real hostname. Browsers also require HTTPS for camera barcode scanning.

```nginx
location / {
    client_max_body_size 110m;
    proxy_pass http://127.0.0.1:3030;
    proxy_http_version 1.1;
    proxy_set_header Host $host;
    proxy_set_header Forwarded "";
    proxy_set_header X-Forwarded-Host $host;
    proxy_set_header X-Forwarded-Proto https;
    proxy_set_header X-Forwarded-Port 443;
    proxy_set_header X-Forwarded-For $remote_addr;
    proxy_cache off;
}
```

Google sends confidential OAuth values in the callback query string. Define a log format in the Nginx `http` context that records the path without its query string or referrer. [Nginx access log documentation](https://nginx.org/en/docs/http/ngx_http_log_module.html)

```nginx
log_format cabinet_path_only '$remote_addr [$time_local] "$request_method $uri $server_protocol" '
                             '$status $body_bytes_sent';
```

Use this format for access logs on both Cabinet virtual hosts. Replace any access log that records the raw request line or query string.

```nginx
access_log /var/log/nginx/cabinet-access.log cabinet_path_only;
```

Check `https://catalog.example.org/up`, then sign in, open **My collections**, and create an item with a photo. Verify browsing through the public hostname for any collection you publish. If you publish an audio file, verify playback and seeking through the proxy. For troubleshooting, use `docker compose ps` and `docker compose logs --tail=100 app db` on the server.

## Update

Take a backup before an update involving database migrations. Push the release to `main` on GitHub, then run the deploy script on the server. The default Compose project name is `cabinet`. If your installation uses an override, keep that name so Compose reuses the existing database and media volumes. Expect a brief pause while Rails prepares the database. Review completed migrations before attempting to run an older release against the updated database.

```sh
./scripts/deploy
```

The script requires a clean `main` checkout and fast-forwards it to the fetched commit. If the update changes `scripts/deploy`, the script restarts with the new copy before building. After a Git deployment passes its service health checks, `.deployed-revision` records the deployed commit. Use `./scripts/deploy --no-pull` to deliberately build the source already on disk, such as an unpacked snapshot.

The ownership migration assigns existing collections to the sole existing account, or to the sole existing account in `CABINET_ADMIN_EMAILS` when there are several. Make sure the setting identifies the original collection owner before running this migration on a shared installation.

PostgreSQL minor updates can be pulled and applied during a maintenance window. A PostgreSQL major upgrade needs a separate migration procedure. Keep the PostgreSQL volume mounted at `/var/lib/postgresql` for the PostgreSQL 18 image.

## Backup and restore

Back up the database and media files together. The example pauses the Rails service to keep the two backups consistent. The database remains online. The `media` volume contains cover photos and audio attachments. Allow disk and backup space for the retained audio files, which can be up to 100 MiB each. Retain a protected copy of `.env` separately from the data files and store the backup off-host with encryption.

```sh
(
  set -eu
  umask 077
  mkdir -p "$HOME/cabinet-backups"
  backup_dir=$(mktemp -d "$HOME/cabinet-backups/backup-XXXXXXXX")

  docker compose stop app
  trap 'docker compose start app >/dev/null' EXIT
  docker compose exec -T --user postgres db \
    pg_dump --format=custom --no-owner --dbname=catalog_production > "$backup_dir/catalog.dump"
  docker compose run --rm --no-deps -T app \
    tar -C /rails/storage -czf - . > "$backup_dir/storage.tar.gz"
  docker compose start app
  trap - EXIT
  printf 'Backup saved in %s\n' "$backup_dir"
)
```

Test restores using a fresh Compose project with empty volumes. Restore with the same code revision and PostgreSQL major version as the backup. Only restore archives from a trusted backup. Replace the sample directory with the saved backup path and use an unused port.

```sh
backup_dir=/path/to/saved/backup

docker compose -p cabinet-restore up --detach --wait db
docker compose -p cabinet-restore build app
docker compose -p cabinet-restore exec -T --user postgres db \
  pg_restore --exit-on-error --single-transaction --no-owner --no-acl \
  --role=catalog --dbname=catalog_production < "$backup_dir/catalog.dump"
docker compose -p cabinet-restore run --rm --no-deps -T app \
  tar --no-same-owner -xzf - -C /rails/storage < "$backup_dir/storage.tar.gz"
APP_PORT=3031 docker compose -p cabinet-restore up --detach --wait
```

Verify the records, photos, and any audio files through the restored app before switching traffic. The restore uses separate Compose volumes so the original data remains available. Keep the Compose project name stable for normal operation because the project name determines which named volumes the stack uses.
