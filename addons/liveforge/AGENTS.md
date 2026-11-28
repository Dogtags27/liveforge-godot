# Liveforge: notes for coding agents

Liveforge connects a Godot 4.7 game to Flagsmith (feature flags, remote config, segments, A/B
experiments). GDScript only. This file is for an agent working in a game project that uses it.
When this file and the code disagree, the code wins: `runtime/liveforge.gd` (the `Liveforge`
autoload) and `runtime/lf_settings.gd` (settings).

| Path | Ships in builds | What |
|---|---|---|
| `runtime/` | yes | `liveforge.gd` (autoload), settings, pure helpers, event queue, F10 debug overlay |
| `editor/` | no (editor only) | dock, inspector "Bind to Flagsmith", Admin API client, codegen, export guard |
| `cli.gd` | not used | headless CLI for agents and CI |

## Setup

Enable the plugin (Project Settings > Plugins > Liveforge). That adds the `Liveforge` autoload and
registers these settings in `project.godot`:

| Key | Default | Meaning |
|---|---|---|
| `liveforge/connection/api_url` | `http://127.0.0.1:8000/api/v1/` | Flagsmith API base, ending in `/api/v1/`. Outside browsers `localhost` becomes `127.0.0.1` |
| `liveforge/connection/web_api_url` | `""` | HTTPS API for Web exports (no mixed content). Empty = `api_url` |
| `liveforge/connection/environment_key` | `""` | Client environment key. Public by design: it ships in builds |
| `liveforge/connection/project_id` | `0` | Project id, used by editor tooling and the CLI |
| `liveforge/connection/dashboard_url` | `""` | Dashboard the dock opens. Empty = `api_url` without `/api/v1/` |
| `liveforge/sync/refresh_interval_sec` | `60.0` | Release builds. ±10 % jitter, ×2 back-off per failure (max ×8) |
| `liveforge/sync/dev_refresh_interval_sec` | `2.0` | Debug builds while hot reload is on |
| `liveforge/sync/hot_reload_in_debug_builds` | `true` | Use the fast interval in debug builds |
| `liveforge/events/enabled` | `true` | Send exposures and `track()` events |
| `liveforge/events/flush_interval_sec` | `10.0` | Event batch interval |

The **admin key** (organisation API key) is for editor tooling and the CLI only. The editor reads
it from EditorSettings `liveforge/admin_api_key` (the dock's *Import local stack* writes it). The
CLI reads `$LIVEFORGE_ADMIN_KEY` first, then that EditorSettings file. Never put it in
`project.godot`, an export preset, or any file under `res://`. If the key turns up in an exported
text file, the export plugin leaves that file out and marks the export failed.

At export time the plugin also bakes `res://liveforge_defaults.json` (the dock's last flag snapshot,
used as first-launch defaults) and `res://liveforge_build.json` (from `LIVEFORGE_WEB_API_URL` /
`LIVEFORGE_ENVIRONMENT_KEY` env vars, if set).

## Runtime API (`Liveforge` autoload)

Getters are synchronous and never block. A value resolves to the live flag, else this identity's
cached flags from last session (`user://liveforge/flags_cache.json`), else the baked defaults, else
the `default` you pass.

```gdscript
if not Liveforge.is_ready():
	await Liveforge.flags_ready              # fires exactly once: live, cached or defaults
if Liveforge.is_enabled("dash_enabled"):
	_enable_dash()
var speed: float = Liveforge.get_value("player_speed", 220.0)
var order: Array = Liveforge.get_json("room_order", ["hall"])
Liveforge.set_trait("level", 3)
Liveforge.track("room_1_complete")
```

| Call | Behaviour |
|---|---|
| `is_enabled(feature, default := false) -> bool` | Enabled state; `default` if the flag is unknown |
| `get_value(feature, default = null)` | Value converted to `default`'s type: bool, int, float, String, StringName, Color (`#hex` or `r, g, b[, a]`), Vector2/3 (`x, y[, z]`), Dictionary/Array (JSON). Unknown flag, null value or failed conversion → `default`. **Ignores `enabled`**: check `is_enabled` too if the flag is also a switch |
| `get_json(feature, default = {})` | `get_value` with a Dictionary default (pass `[]` for arrays) |
| `variant(feature) -> String` | Served variant key (`"control"` or a variant key). `""` if the flag is unknown **or disabled**. Records nothing |
| `expose(feature) -> bool` | Queues one `$flag_exposure`. Only when the flag is enabled, the identity is in a running experiment (`in_experiment`) and flags came from the server this session. De-duplicated per (feature, identity, variant, experiment). True if recorded |
| `experiment(feature) -> String` | `expose()` then `variant()` |
| `track(event, value = null, metadata := {})` | Custom event for metrics; `value` feeds count/sum/mean. Names starting with `$` are rejected |
| `set_trait(key, value)` / `set_traits(dict)` | Segment traits (bool, int, float, String; others sent as strings). Debounced 0.25 s, then flags re-evaluate |
| `get_traits()`, `get_identity()` | Auto traits: `platform`, `locale`, `game_version`, `engine_version`, `local_day`, `debug_build` |
| `set_identity(id, persist := true)` | Replace the anonymous `player-<uuid4>` (saved in `user://liveforge/identity.cfg`) after login; flags re-evaluate |
| `refresh()` | Fetch now (also on a timer and on window focus) |
| `flush()` | Send queued events now (otherwise every `flush_interval_sec`) |
| `await drain(timeout_sec := 8.0) -> bool` | Flush and wait for delivery. Use before quitting a short-lived run, and on Web |
| `is_configured()`, `is_live()`, `is_ready()` | URL and key set / flags came from the server this session / `flags_ready` has fired |
| `get_flags()`, `get_status()`, `preview_persona()` | Snapshots for tools; persona name in the dock's *View as* preview (events are off there) |

Signals: `flags_ready`, `flags_updated(changed: PackedStringArray)` (any sync that changed flags,
including the first), `flag_changed(name, old_value, new_value)` (not on the first sync),
`sync_failed(message)`, `events_delivered(accepted)`, `events_failed(code, message)`.

**Command-line overrides** (user args after `--`, for bots and CI):
`--liveforge-identity=ID`, `--liveforge-trait=key=value` (repeatable; `true`/`false` and numbers
are parsed), `--liveforge-api-url=URL`, `--liveforge-env-key=KEY`, `--liveforge-no-cache`,
`--liveforge-refresh=SECONDS` (minimum 0.5).

## Property bindings

Node metadata `_liveforge_bindings` = `{"property": "feature_name"}`. The inspector's
*Bind to Flagsmith* writes it into the scene (exported bool, int, float, String, Color, Vector2).
In code, set it before the node enters the tree, because bindings register on `node_added`:

```gdscript
var boss := BossScene.instantiate()
boss.set_meta(&"_liveforge_bindings", {"speed": "boss_speed"})
add_child(boss)
```

While the flag is enabled, the property gets the remote value, converted to the authored value's
type. While it's disabled or missing, the property keeps the value authored in the scene. Bindings
re-apply on every change.

## Typed codegen

`res://liveforge/flags.gd` (`class_name Flags`) is generated from the project's features by the
dock's *Generate typed flags* or `cli.gd -- codegen`. Don't edit it by hand; regenerate it after you
add features. For each feature it generates:

- `const NAME := &"name"`;
- `name_enabled() -> bool` (or `name()` if the name already ends in `_enabled`);
- for standard features with an initial value, `name(default: T = initial) -> T`, typed bool/int/float/String from that value;
- for multivariate features, `NAME_VARIANTS`, `name_variant()` and `expose_name()`.

Identifiers are sanitised: `boss.speed-v2` becomes `boss_speed_v2`, a leading digit gets `f_`, and
keywords get `_flag`. `Flags` resolves after Godot rescans (editor focus, or
`godot --headless --path . --import`).

## Rules

1. **Call `expose()` (or `experiment()`) where the variant is shown, not where it's read.** A loading
   screen that reads the variant for prefetching uses `variant()`. The screen the player actually
   sees calls `expose()`.
2. **`variant()` returns `""` for a disabled flag**. Before an experiment starts, Flagsmith already
   assigns variants but serves the flag disabled. Always show control for `""`, for `"control"` and
   for anything unknown:
   ```gdscript
   match Liveforge.experiment("onboarding_style"):
   	"learn_by_doing":
   		_show_learn_by_doing()
   	_:
   		_show_guided()   # control, "", offline, unknown
   ```
3. **Feature names must match Flagsmith exactly** (case, underscores). Exposures are counted by
   `feature_name` and a typo records nothing, silently. The same goes for `track()` names and the
   metric's event. Use `Flags.*` constants, or check the name with `cli.gd -- flags`.
4. **Never put the admin key in `res://`**, `project.godot`, export presets, CI logs or commits. The
   client environment key is the only key that belongs in the project.
5. **Bots and tests must be variant-blind.** Automated players, GUT tests and CI runs never read the
   experiment flag or branch on the variant. They play the code path the game chose. Don't point
   automated runs at an environment with a running experiment unless the design includes them. Never
   re-weight a running experiment: an identity that sees two variants is quarantined.

## Verifying headlessly

```sh
G="godot --headless --no-header --path ."
$G --import                                        # rescan: new scripts, class_name Flags
$G -s res://addons/liveforge/cli.gd -- check       # compile every script, autoloads included
$G -s res://addons/liveforge/cli.gd -- status --json
```

`--import` exits 0 even when scripts are broken, and `--check-only` can't see autoloads. Use `check`
(optionally `check <dir>...`; it skips hidden folders and folders with a `.gdignore`). It exits 1
and lists the scripts that fail to compile, and the compiler errors go to stderr.

### CLI (`addons/liveforge/cli.gd`)

`godot --headless [--no-header] --path <project> -s res://addons/liveforge/cli.gd -- <command> [args]`

| Command | Needs | Does |
|---|---|---|
| `status` | nothing | Prints the API URL, whether the client and admin keys are set and accepted, whether the API is reachable, and the project and environment names |
| `flags` | client key | Every flag in the environment: name, type, enabled, value (environment defaults, no identity) |
| `codegen [--out=PATH]` | admin key, project | Writes `res://liveforge/flags.gd`, and only if the generated code compiles |
| `create <name> [--value V] [--description D] [--enabled]` | admin key, project | New standard feature, disabled in every environment; `--enabled` turns it on in the configured environment only. Fails if the name exists |
| `set <name> [<value>] [--enabled true\|false] [--string]` | admin key, client key | Environment default value and/or enabled state. Whole numbers and `true`/`false` are stored typed unless `--string`. Prints what Flagsmith stored |
| `experiments` | admin key, client key | ID, name, feature and status |
| `check [<dir>...]` | nothing | Compile check (above) |

- **Options:** `--json` (one JSON object on stdout with `"ok"`; add `--no-header` before `-s` so
  Godot's banner stays out of stdout), `--api-url=`, `--env-key=` and `--project=` (override
  Project Settings), `--allow-prod`.
- **Production guard:** `create --enabled` and `set` refuse an environment whose name contains
  `prod` unless you pass `--allow-prod`. Only pass it when a human asks.
- **Exit codes:** 0 ok, 1 error, 2 usage.
- **Keys:** they are never printed (output is redacted). The CLI removes the runtime autoload, so it
  creates no player identity.
- **Environment:** the CLI writes to whatever environment `environment_key` points at, which in many
  projects is the production client key. Pass `--env-key=` for a dev or test environment.

## Experiments

Use the **`flagsmith-prove-it`** Agent Skill (`skills/flagsmith-prove-it/` in the Liveforge repo;
install steps in its README). It pre-registers the hypothesis, creates the multivariate flag (with
the variant at weight 0), the metric and the experiment (with the rollout disabled until start), wires
`experiment()` and `track()` with its GDScript adapter, checks bucketing, and gates start and
completion on human approval. Don't hand-roll experiment creation through the Admin API.
`cli.gd -- experiments` shows their status. The editor dock shows results.
