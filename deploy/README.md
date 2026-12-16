# Running the release

The image runs one non-root Phoenix release. Caddy terminates HTTPS for
`https://beats.nocode-to-knowcode.com` and proxies HTTP, SSE and LiveView
WebSockets to port 3000. Keep the listener private: Phoenix trusts Caddy's
`X-Forwarded-Proto`. No database, asset builder or registry push is needed.

## Local smoke test

From the repo root on a development machine with Docker:

```sh
docker build -t local/one-billion-beats:local .
state=$(mktemp -d)
(umask 077; printf 'SECRET_KEY_BASE=%s\n' "$(openssl rand -hex 64)" > "$state/.env")
cp deploy/compose.yml "$state/"
docker compose -f "$state/compose.yml" config --quiet

docker run -d --name beats-smoke --pull never --env-file "$state/.env" \
  --cpus .5 --memory 512m --memory-swap 512m --pids-limit 128 \
  --read-only --tmpfs /tmp:size=16m,mode=1777 \
  -v beats-smoke-rooms:/data -p 127.0.0.1:13000:3000 local/one-billion-beats:local

probe() {
  curl --retry 20 --retry-all-errors --retry-delay 1 -fsS \
    -H 'Host: beats.nocode-to-knowcode.com' -H 'X-Forwarded-Proto: https' \
    "http://127.0.0.1:13000$1" -o /dev/null -w '%{http_code}\n'
}
probe /rooms/42
probe '/rooms/42?view=live'
probe /app.js
docker exec beats-smoke test -w /data
```

Expect three 200s and a writable data directory. Remove the disposable
container with `docker stop beats-smoke && docker rm beats-smoke`. Running
the same `docker run` again with the same volume preserves snapshots. Remove
`$state/.env` when finished. Use the normal `mix phx.server` on port 4042
for interactive local development; the release expects the HTTPS origin.

## Configuration examples

- [compose.yml](compose.yml) expects a prebuilt local image, an external
  `edge` network shared with Caddy, and a mode-0600 `.env` next to the
  operator's copy of the file **outside the checkout**. Set a unique, stable
  `SECRET_KEY_BASE` (at least 64 random characters). Never commit it or pass
  it to the build. The local smoke secret is disposable.
- [one-billion-beats.caddy](one-billion-beats.caddy) is a Caddy 2 site
  fragment. The default reverse proxy handles streaming and upgrades. If
  changing `PHX_HOST` (hostname only) or `PORT`, update the site and health
  check to match. Use `/rooms/42` for the external 200 probe; `/` redirects.
- Use service `app`, image repo `local/one-billion-beats` with a pinned build
  tag, and deployer mode `up`, **not** `rollout`. Stop the old writer before
  starting its replacement. A brief reconnect is expected. Never scale out.
- The named `rooms` volume mounts at `/data` (`BEATS_DATA_DIR`). Keep it on a
  local filesystem with locking, atomic rename and directory sync. The image
  locks that directory at startup; a second writer must not start. A bind
  mount must already be writable by UID/GID 65534. Stop the writer before
  copying or restoring the entire volume, preserve ownership, and keep a
  backup before reverting to an earlier image. Do not use `down -v`. See
  [storage](../docs/storage.md) for snapshot recovery.
