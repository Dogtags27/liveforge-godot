# Verified API notes for the build (checked Nov 26 2026)

Sources:
- Flagsmith `main` @ 98fa536 (Nov 26 2026); latest release v2.295.2 (2026-11-23).
- flagsmith-js-client v12.6.0 @ 1a0336e.
- Godot 4.7 stable docs.

File paths below are in the Flagsmith repo unless noted.

---

## 1. Self-hosting (Flagsmith ≥ 2.291)

- **Defaults:** the repo `docker-compose.yml` already sets `EXPERIMENTATION_ENABLED=true` and `WAREHOUSE_CREDENTIALS_SECRET` (defaults to `DJANGO_SECRET_KEY`), and runs a **task-processor** service. Results and exposure refreshes run as tasks.
- **Warehouse:** "Flagsmith database" (Postgres) mode, added in v2.289.0. Docs label it "for evaluating experimentation only".
- **Enable per environment over the API:**
  ```
  POST /api/v1/environments/{env_key}/warehouse-connections/
  {"warehouse_type":"postgres","config":{"source":"flagsmith_database"}}
  ```
  Returns 409 if a connection already exists. UI path: Environment Settings › Warehouse › Flagsmith database › Enable.
- **Feature Health UI** is gated by the Flagsmith-on-Flagsmith flag `feature_health`. The API itself is not gated (unverified on self-hosted).
- **CORS** is allowed by default (`CORS_ORIGIN_ALLOW_ALL = not COOKIE_AUTH_ENABLED`). `X-Environment-Key` and `Flagsmith-SDK-User-Agent` are allowed headers. Web builds need the API over **HTTPS**, because there's no mixed content from https pages. itch.io serves HTML5 games from `https://html-classic.itch.zone` (unverified).

## 2. Client (runtime) REST, mirroring the JS SDK

**Headers on every call:**
- `X-Environment-Key: <client env key>`
- `Content-Type: application/json; charset=utf-8` on anything except GET
- `Flagsmith-SDK-User-Agent: liveforge-godot/<ver>`

**Identify with traits:**
```
POST {api}/api/v1/identities/
{"identifier":"u1","transient":false,
 "traits":[{"trait_key":"lvl","trait_value":3,"transient":false}]}
# no traits: GET {api}/api/v1/identities/?identifier=u1[&transient=true]
```

**Response:**
```
{"identifier":"u1","traits":[{"trait_key","trait_value"}],
 "flags":[{"feature":{"id","name","type"},"enabled","feature_state_value","reason",
   "variant":"<key>|control|null",
   "metadata":{"experiment":{"id","name","in_experiment"}}}]}
```
- `variant` is set only for multivariate flags.
- `metadata` is present only while an experiment is **RUNNING**.
- `in_experiment` is true only when the served state is the experiment's rollout override.

**Exposure, as `getExperimentFlag` does it:**
- No extra request; it uses the cached identity flags.
- Record an exposure only if: an identity is set, the flag is enabled, `metadata.experiment.in_experiment` is true, and the flags are fresh from the server (not cache).
- Then enqueue `$flag_exposure` with `value = variant` and `metadata.experiment_id`.

**Events:**
```
POST {api}/api/v1/events      (self-hosted; regex ^events/?$)
{"events":[{"event":"$flag_exposure","feature_name":"onboarding_style","identifier":"u1",
  "value":"variant_b","traits":{"lvl":3},
  "metadata":{"experiment_id":12,"sdk_version":"liveforge-godot/0.1"},
  "timestamp":1795000000000}]}
```
- **Timestamps** are **milliseconds**: integer, ≤ 10 days old, ≤ 24 h in the future.
- **Values:** `value` is a string. Custom events (`track()`) send `feature_name: null`. Event names starting with `$` are reserved.
- **Limits:** name ≤ 256 chars, value ≤ 128 KiB, traits ≤ 32 KiB, metadata ≤ 8 KiB, batch ≤ 2 MiB.
- **Responses:**
  - `202 {"accepted":n,"rejected":[{"index","error"}]}`
  - `400` if none were accepted
  - `404` if the environment isn't on the Flagsmith-database warehouse
  - `413` if the batch is too large
- **JS SDK batching to copy:** buffer 1000; flush every 10 s or when full; 3 s timeout; 3 attempts with full-jitter backoff (1 s × 2^n).
  - Keep the batch on 408, 429, 502, 503, 504 or a network error.
  - Drop on any other 4xx.
  - 401 or 403 disables tracking.
  - De-dupe exposures on (event, feature_name, identifier, value, experiment_id).
- **Hard rules:**
  - `feature_name` must exactly equal the Flagsmith feature name; the results SQL filters on it.
  - An identity exposed to more than one variant is quarantined, so never change experiment weights mid-run.

## 3. Admin (management) API — editor only, never ship the key

- **Auth:** `Authorization: Api-Key <org/master key>` (or `Token <token>`). Needs environment-admin rights plus `EXPERIMENTATION_ENABLED`.
- **Base path:** `/api/v1/environments/{env_key}/`

| Action | Call |
|---|---|
| Create metric | `POST experiment-metrics/` `{"name","aggregation":"occurrence\|count\|sum\|mean","direction":"up\|down\|informational","definition":{"version":1,"event":"level_1_complete"}}` |
| Create experiment | `POST experiments/` (body below). Feature must be multivariate, every variant keyed (`control` is reserved); 409 if an active experiment already exists for the feature |
| Start | `POST experiments/{id}/start/` (locks the flag, enables the rollout) |
| Pause | `POST experiments/{id}/pause/` |
| **Ship winner** | `POST experiments/{id}/complete/` `{"rollout_decision":"control\|variant\|disable","rollout_variant":OPT}`. Final; there is no "stop". Needs ≥ 2.295.0 |
| Adjust rollout | `PATCH experiments/{id}/rollout/` |
| Results | `POST experiments/{id}/results/refresh/` (202, at most once per 5 min) then `GET experiments/{id}/results/`. Same pattern for `exposures/` |

**Experiment create body:**
```json
{"feature":ID,"name":"Onboarding style","hypothesis":"…",
 "metrics":[{"metric":MID,"expected_direction":"increase"}],
 "experiment_rollout":{"enabled":false,"rollout_percentage":100,
   "feature_state_value":{"type":"string","value":"control"},
   "multivariate_feature_state_values":[{"multivariate_feature_option":OPT,"percentage_allocation":50}]}}
```

> **Create with `"enabled": false`; `start` enables it.**
> - **Why:** the rollout is a system segment override written at create time with this `enabled`. An enabled override serves the variant immediately, *even while the experiment is `created`* (`services.py`: "An enabled override is already enrolling identities, whatever the experiment's status says").
> - **Observed:** a no-skill baseline run that created with `enabled: true` served the variant for about 85 s before start.
> - **Even when disabled:** identities are *assigned* a variant before start, with `enabled=false`. An SDK that reads the variant without checking `enabled` would show it early. Liveforge's `variant()` returns `""` for a disabled flag.

**Results payload:**
```
{"results":{"as_of","is_final","payload":{"srm_p_value",
  "metrics":[{"metric_id","variants":{"control":{"n","sum","sum_squares"},"b":{...}},
    "inference":{"b":{"lift","ci_low","ci_high","chance_to_win"}|null},
    "conversions_timeseries"}],
  "exposures_timeseries"}}}
```
- `chance_to_win` is the win probability.
- `ci_low` / `ci_high` are the 95 % credible interval.
- `n` is the number of identities.
- `inference` is **null below 50 identities per variant or 5 conversions per variant**.

## 4. Feature Health

- **Create the provider:** `POST /api/v1/projects/{project_id}/feature-health/providers/` `{"name":"Webhook"}`. The response includes the signed `webhook_url`; `GET` on the same path lists providers.
- **Post an event** (no auth):
  ```json
  POST /api/v1/feature-health/<signed>
  {"feature":"exact_name","environment":"Environment NAME","status":"unhealthy|healthy",
   "reason":{"text_blocks":[{"title":"..","text":".."}],"url_blocks":[{"title":"..","url":".."}]}}
  ```
- **Gotchas:**
  - On v2.295.2 **both block lists are required** (send empty arrays if needed).
  - Returns 400 if the feature name doesn't match.
  - There's no segment field, so put the segment name in `reason`. The relay decides what to roll back.

## 5. Webhooks

- **`FLAG_UPDATED`** fires for every FeatureState change, **including segment overrides**. The payload's `new_state.feature_segment` = `{"segment":{"id","name","description"},"priority"}`. Signed with HMAC-SHA256 in `X-Flagsmith-Signature`.
- **Segment rule edits do NOT fire `FLAG_UPDATED`.** They only produce an organisation `AUDIT_LOG_CREATED` webhook, so poll/diff or listen to audit webhooks for patch notes on rule edits.
- **Deleting a segment override:** whether a webhook fires is unverified, so the relay should also poll.

## 6. Flagsmith CLI (for the Agent Skill)

- **Commands:** `init`; `flag list|get|update --weight key=% |enable|disable|delete --segment`; `segment list|get|create --rules @f.json|update|delete`; `feature create|get|variant add --key --weight`; `environment …`; `evaluate --identity --trait --test`; `auth token`; `api <path> [--sdk] [--input -]`.
- **Conventions:** `--json` / `--jq <expr>`. For self-hosted, set `FLAGSMITH_API_URL` and `FLAGSMITH_API_KEY_<host_port>`.
- **No experiment or metric commands**, so use `flagsmith api environments/{key}/experiments/ --input -` and so on.
- **Versions:** CLI v2.0.0+; flag writes need Flagsmith ≥ 2.263.0.
- **Agent Skills spec** (agentskills.io):
  - A folder named after the skill, containing `SKILL.md` with YAML `name` (≤ 64 chars, lowercase letters and hyphens, matches the folder) and `description` (≤ 1024 chars).
  - Optional `scripts/`, `references/`, `assets/`.
  - Keep the body under about 500 lines / 5k tokens.

## 7. Godot 4.7 notes

- **Target:** Godot **4.7.2** stable (4.8 is in beta; an RC may land mid-event, so don't switch).
- **Docks:** `add_control_to_dock` / `add_control_to_bottom_panel` are **deprecated**. Use `add_dock(EditorDock)` / `remove_dock()`, then `queue_free()` yourself. `EditorDock` is new in 4.6 and marked experimental; `default_slot = DOCK_SLOT_BOTTOM` puts it in the bottom panel. Use the `EditorInterface` singleton (not `get_editor_interface()`).
- **Inspector:** `EditorInspectorPlugin._parse_property(object, type, name, hint_type, hint_string, usage_flags, wide)`.
  - Return `false` to keep the built-in editor.
  - `add_custom_control(Button)` adds a "Bind" button; `add_property_editor()` needs an `EditorProperty`.
  - Only properties shown in the inspector (`@export`) reach the plugin. Arrays and Dictionaries can be bound as a whole, not per element.
- **Export:** `EditorExportPlugin.add_file(path, bytes, remap)` in `_export_begin`/`_export_file` bakes the defaults snapshot. There's no abort API: call `get_export_platform().add_message(EXPORT_MESSAGE_ERROR, cat, msg)`, which marks the export failed when it ends. Use this for the admin-key guard.
- **Web:** `HTTPRequest` uses browser `fetch`.
  - Subject to CORS and mixed-content rules.
  - Progresses at most once per frame, with no threads.
  - Poll; there's no SSE.
- **`user://` on Web:**
  - Backed by IndexedDB and synced asynchronously, so don't quit in the same frame as a write.
  - Can fail in incognito or third-party-cookie-blocked iframes. Check `OS.is_userfs_persistent()` and fall back to an in-memory cache.
- **Tests:** GUT **9.7.1** for 4.7.x. CI:
  ```
  godot --headless --path . --import && godot --headless --path . -s addons/gut/gut_cmdln.gd -gdir=res://test -ginclude_subdirs -gexit
  ```
- **Art:** Kenney packs are CC0, no attribution required: Tiny Dungeon, Roguelike/RPG pack, Micro Roguelike, Pixel Platformer.

## 8. Competition (Nov 26)

- **Godot + Flagsmith:** none found on GitHub, the Asset Library or the Asset Store.
- **Inspector-to-remote-config binding and shipped-build tuning:** none found. The closest tools are local or debug only:
  - GDTuner
  - GameSpice Workbench
  - Scene Exported Properties Dashboard
  - Godot's Remote dock
**Other Godot live-ops tools and what they lack:**

| Tool | Self-hosted | Flags + segments | Bayesian experiments | Editor tooling |
|---|---|---|---|---|
| GameAnalytics | no | — | — | no |
| ByteBrew | no | — | — | no |
| Joystick | no | config only | no | no |
| horizOn | KV only | no | no | no |
| GameBackendSDK | your own backend | flags | no | no |
| Talo | yes | config only | no | no |
| PostHog | yes | flags | no | no |
| Unofficial LaunchDarkly client | no (stale) | — | — | — |
