# Liveforge stack: self-hosted Flagsmith in one command

Flagsmith **v2.295.2** (API, dashboard, task processor, Postgres) with Experimentation enabled,
Caddy for HTTPS, and a one-shot `bootstrap` container that seeds the *Patch Day* demo.
You only need Docker (Docker Desktop on Windows/macOS).

| Service | What it does |
|---|---|
| `postgres` | Flagsmith database (named volume `pgdata`). Also stores SDK events for experiments. |
| `migrate-db` | Runs migrations, then exits (as upstream). |
| `flagsmith` | API + dashboard on `http://localhost:8000` (bound to 127.0.0.1). |
| `task-processor` | Background tasks: experiment results, exposures, webhooks. |
| `caddy` | HTTPS on `https://localhost:8443` (local CA), or Let's Encrypt for a public domain. Also the **SDK-only edge** on `127.0.0.1:8090`. |
| `bootstrap` | Creates the admin, org, project, environments, master API key and demo flags, then exits. |

## Quickstart

```sh
cd stack
cp .env.example .env       # optional for local dev; edit the secrets
docker compose up -d       # first start takes 1-2 minutes (migrations)
docker compose logs -f bootstrap
```

> **Without a `.env` file the stack uses well-known development secrets** (`DJANGO_SECRET_KEY`,
> Postgres password, admin password `liveforge-change-me`). That's fine on your own machine.
> Never expose it like that.

When the log ends with `bootstrap complete`, everything is in **`stack/.liveforge/credentials.json`**:

| Field | Meaning |
|---|---|
| `api_url` | `https://localhost:8443/api/v1/` (or `https://<LIVEFORGE_DOMAIN>/api/v1/`). Use for Web builds. |
| `api_url_internal` | `http://localhost:8000/api/v1/`. Plain HTTP for the editor and desktop builds. |
| `dashboard_url`, `dashboard_url_internal` | Dashboard over HTTPS / HTTP. |
| `admin_email` | Dashboard login (the password is `ADMIN_PASSWORD`). |
| `organisation_id`, `project_id` | "Liveforge Demo" / "Patch Day". |
| `environments.<Development\|Playtest\|Production>` | `{ "id", "client_key" }`. The client key is the `X-Environment-Key` that ships in game builds. |
| `master_api_key` | Organisation admin key (`Authorization: Api-Key <key>`). **Editor/CI only. Never ship it.** |
| `flagsmith_version`, `caddy_root_cert` | Server version, and the path of Caddy's local root CA (see below). |

The bootstrap is idempotent. Run it again any time with `docker compose up -d` or
`docker compose run --rm bootstrap`. It only creates what's missing and never overwrites
flag values you changed in the dashboard.

Seeded flags (in all three environments):

| Feature | Type | Default |
|---|---|---|
| `player_speed` | standard | enabled, value `220` (integer) |
| `boss_speed` | standard | enabled, value `140` (integer) |
| `dash_enabled` | standard | enabled (replaces `double_jump`, which older stacks may still have) |
| `patch_notes_enabled` | standard | enabled |
| `onboarding_style` | multivariate | enabled, control `"guided"`; variant key `learn_by_doing` (value `"learn_by_doing"`, 0 % by default) |
| `aa_check` | multivariate | enabled, control `"a"`; variant key `b` (0 % by default). The A/A check, never read by the game |
| `live_event` | standard | disabled; JSON content switched on by the `live_event_window` segment |
| `new_rooms` | standard | **disabled**: rooms 2–4 are a staged rollout, switched on by the `new_rooms_rollout` and `testers` segments |
| `room_order` | standard | enabled, `["hall", "gallery", "keep"]`. Reorder, or remove a room as a kill switch |
| `room_layouts` | standard | enabled, `{}`. `{"hall": [11 rows of 20 to 80 characters]}` replaces a map (wider than 20 scrolls); invalid layouts are ignored |
| `room_tuning` | standard | enabled, JSON enemy speeds, fire interval and burst size per room, applied live |
| `difficulty` | standard | enabled, `"normal"`; `"hard"` for the `veterans` segment |
| `heart_pickups` | standard | enabled |
| `splash_texts` | standard | enabled, `[]`. JSON list of home-screen splash lines (built-in lines when empty; teaching lines are dropped) |
| `story_enabled` | standard | enabled. Story slides between rooms |

Seeded segments (project-wide), each with an override in every environment:

| Segment | Rule | Override |
|---|---|---|
| `live_event_window` | trait `local_day` within the event dates (`LIVEFORGE_EVENT_START`/`END`) | `live_event` on, with JSON content |
| `new_rooms_rollout` | `PERCENTAGE_SPLIT` 50 on the identity key (a stable hash) | `new_rooms` on |
| `testers` | trait `cohort` `IN` `dev,preview` (debug builds and editor previews) | `new_rooms` on |
| `veterans` | trait `runs_completed` ≥ 1 (sent by the game after a full run) | `difficulty` = `hard` |

Every environment also has the **Flagsmith database** warehouse enabled, so `POST /api/v1/events`
is accepted (202) and experiments can compute results.

## Log in to the dashboard

Open <http://localhost:8000> (or <https://localhost:8443> once you trust the CA). Sign in with
`ADMIN_EMAIL` / `ADMIN_PASSWORD` (defaults: `admin@example.com` / `liveforge-change-me`).
The first admin is a superuser, so Django admin is available at `/admin/` too.

## HTTPS on localhost: trust Caddy's local CA

Browsers block plain-HTTP API calls from HTTPS pages (mixed content), so Web exports need the
HTTPS URL. Caddy signs `localhost` and `127.0.0.1` with its own CA. The bootstrap copies that root
certificate to `stack/.liveforge/caddy-root.crt`. If the file is missing, copy it with
`docker compose cp caddy:/data/caddy/pki/authorities/local/root.crt .liveforge/caddy-root.crt`.

- **Windows** (current user, no admin needed):
  `certutil -user -addstore Root .liveforge\caddy-root.crt`
- **macOS:**
  `sudo security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain .liveforge/caddy-root.crt`
- **Linux** (Debian/Ubuntu):
  `sudo cp .liveforge/caddy-root.crt /usr/local/share/ca-certificates/liveforge-caddy.crt && sudo update-ca-certificates`
  (Fedora: copy to `/etc/pki/ca-trust/source/anchors/`, then `sudo update-ca-trust`).
  Chrome on Linux uses NSS:
  `certutil -d sql:$HOME/.pki/nssdb -A -t C,, -n liveforge -i .liveforge/caddy-root.crt`.
- **Firefox** keeps its own store. Import the file under Settings › Certificates, or set
  `security.enterprise_roots.enabled = true` on Windows/macOS.

Restart the browser afterwards. A reset (`down -v`) creates a new CA, so trust it again after one.

**Godot doesn't use the OS trust store** (it ships its own CA bundle). In the editor and desktop
builds, either use `api_url_internal` (`http://localhost:8000`), or trust the CA in code:
`http_request.set_tls_options(TLSOptions.client(cert))`, where `cert` is an `X509Certificate`
loaded from `caddy-root.crt`. The project setting `network/tls/certificate_bundle_override` also works.
Web exports go through the browser, so they use the OS/browser trust from above.

To skip HTTPS entirely for desktop-only development, just use `http://localhost:8000`.

## Letting web players reach it: the SDK-only edge

Players of a web build on itch.io or GitHub Pages can't reach `localhost`. Exposing Flagsmith itself
would also expose the dashboard and the Admin API. Caddy therefore serves a second, **SDK-only** site on
`127.0.0.1:8090`. It allows only what game clients call:

- `GET`/`POST /api/v1/identities/`
- `GET /api/v1/flags/`
- `POST /api/v1/events`
- `/health`

Everything else returns `404`: the dashboard, every admin endpoint (even with a valid admin key), and
any `DELETE`. Verified:

| Request through `:8090` | Result |
|---|---|
| `/health`, identities, flags | 200 |
| events | 202 |
| `/api/v1/projects/` with admin key | 404 |
| `/api/v1/environments/<key>/featurestates/` with admin key | 404 |
| `/` (dashboard) | 404 |
| `DELETE /api/v1/identities/` | 404 |

To give it a public HTTPS URL without an account or a server, run
`powershell -ExecutionPolicy Bypass -File tools/public_edge.ps1`. It starts a Cloudflare quick tunnel to
`:8090` only and writes the URL to `.liveforge/public_edge.json`. Then
`tools/export_web.ps1` bakes that URL into the web build. The URL changes on each start and lasts as
long as your machine and the tunnel run. Stop it with `tools/public_edge.ps1 -Stop`. For a durable
setup, use a public deployment (below).

## Server deployment (what runs Patch Day's public build)

`docker-compose.server.yml` + `Caddyfile.server` on a small VM (e.g. EC2 t3.medium, Ubuntu 24.04, ports 22/80/443):

- **`LIVEFORGE_DOMAIN`** (the API) serves only what games call: identities, flags, events and health. The dashboard and the Admin API are not reachable from the internet.
- **`LIVEFORGE_PLAY_DOMAIN`** serves the exported web build from `../play`, compressed.
- **The dashboard** stays on the server's `127.0.0.1:8000`. Reach it with `ssh -i key.pem -N -L 8000:127.0.0.1:8000 ubuntu@<server>`, then open `http://127.0.0.1:8000`. The Godot dock and tools use that same address.

```sh
# on the server, in ~/liveforge/stack, with a .env holding the two domains, strong POSTGRES_PASSWORD /
# DJANGO_SECRET_KEY / ADMIN_PASSWORD and PREVENT_SIGNUP=true (chmod 600):
docker compose -f docker-compose.yml -f docker-compose.server.yml up -d
```

**Moving an existing stack's data:**
1. `pg_dump -Fc` the `flagsmith` database.
2. Restore it with `pg_restore --clean --no-owner` into the new `postgres` service before the first full `up`.
3. Copy `.liveforge/credentials.json`, so the bootstrap reuses the same admin key.

## Public deployment (real Let's Encrypt certificate)

1. Point a DNS record (e.g. `flags.example.com`) at the server and open TCP **443**.
2. In `.env`, set strong secrets plus:
   ```sh
   LIVEFORGE_DOMAIN=flags.example.com
   LIVEFORGE_HTTPS_PORT=443
   LIVEFORGE_ACME_EMAIL=you@example.com   # optional, for expiry notices
   ```
3. Run `docker compose up -d`. Caddy gets the certificate (TLS-ALPN challenge on 443), and
   `api_url` becomes `https://flags.example.com/api/v1/`.
4. After the bootstrap finishes, set `PREVENT_SIGNUP=true` in `.env` and run `docker compose up -d`
   again, so strangers can't create accounts. Port 8000 stays bound to 127.0.0.1.

For an HTTP→HTTPS redirect on port 80, add `- 80:80` to the `caddy` ports in a
`docker-compose.override.yml`.

## Stop, reset

```sh
docker compose stop                          # stop, keep data
docker compose down                          # remove containers, keep data
docker compose down -v && rm -rf .liveforge  # wipe everything (DB, CA, credentials)
```

## Troubleshooting

| Symptom | Fix |
|---|---|
| `Cannot connect to the Docker daemon` | Start Docker Desktop and wait for `docker info` to succeed. |
| `port is already allocated` | Set `LIVEFORGE_HTTP_PORT` / `LIVEFORGE_HTTPS_PORT` in `.env` to free ports. |
| Bootstrap failed | `docker compose logs bootstrap`, fix the cause, then `docker compose up -d` (it resumes). |
| `ADMIN_PASSWORD does not match` | You changed the password after the first run. Restore it, or reset with `down -v`. |
| Postgres auth errors after editing `POSTGRES_PASSWORD` | Postgres keeps the first password in its volume. Revert it, or reset with `down -v`. |
| `POST /api/v1/events` returns 404 | That environment has no Flagsmith-database warehouse. Re-run the bootstrap (it enables it on Development, Playtest and Production). New environments need it too: Environment Settings › Warehouse. |
| Browser shows `NET::ERR_CERT_AUTHORITY_INVALID` | Trust `caddy-root.crt` (above) and restart the browser, or use `http://localhost:8000`. |
| Lost `credentials.json` | Re-run the bootstrap. It revokes its old (unrecoverable) master key and writes a new one. |
| Check versions | `curl http://localhost:8000/version/` shows `image_tag` and `experimentation_enabled`. |
