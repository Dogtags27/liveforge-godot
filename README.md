# Liveforge

**Live-ops for Godot, on Flagsmith you host yourself.** Change a shipped game without shipping a build: flags, live-tunable properties, player segments and Bayesian A/B tests, wired into the Godot editor.

[![Godot 4.7](https://img.shields.io/badge/Godot-4.7-478cbf?logo=godotengine&logoColor=white)](https://godotengine.org)
[![Flagsmith self-hosted](https://img.shields.io/badge/Flagsmith-self--hosted%202.295-6837fc)](stack/)
[![CI](https://github.com/Dogtags27/liveforge-godot/actions/workflows/ci.yml/badge.svg)](https://github.com/Dogtags27/liveforge-godot/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-green)](LICENSE)

**Demo video:** *coming Nov 29* · **Playable web build:** *coming* · **[For judges](#for-judges)**

> Built for **WeMakeDevs × Flagsmith — Toggle Wars** (Nov 26–29 2026).
> Entered in **Track 3** (Build on Open Source Flagsmith), **Track 1** (Test Something Real) and **Track 4** (Flagsmith Agent Skills).

---

## The problem

Unity has Unity Gaming Services. Roblox has Experiments. **Godot developers have no open-source way to change a game after it ships.** Today, fixing a boss that's too hard means editing a value, re-exporting, re-uploading and waiting for players to update. Testing whether a tutorial helps at all needs an analytics vendor.

As of Nov 26 2026 there was no Flagsmith integration for Godot on GitHub, the Godot Asset Library or the Asset Store, and no Godot addon that binds an exported property to a remote value from the inspector.

## What Liveforge is

- **A Godot 4.7 addon** in GDScript, with no GDExtension, so it works on web, desktop and mobile.
  - **Runtime SDK:** the `Liveforge` autoload.
  - **Editor tooling:** the Liveforge dock.
- **A one-command self-hosted Flagsmith stack:** Flagsmith 2.295, Postgres, task processor, Experimentation and Caddy HTTPS. A bootstrap script provisions the project, the environments and the seed flags.
- **`flagsmith-prove-it`:** an Agent Skill that takes a coding agent from hypothesis to a shipped experiment winner using the Flagsmith CLI. *(Track 4. In progress.)*
- **One pre-registered experiment** in the demo game *Patch Day*: tutorial vs learn-by-doing. *(Track 1. In progress; [pre-registration draft](experiments/onboarding/PREREGISTRATION.md).)*

```gdscript
if Liveforge.is_enabled("double_jump"):
    can_double_jump = true
var speed: float = Liveforge.get_value("player_speed", 220.0)   # typed, never blocks a frame
var style := Liveforge.variant("onboarding_style")             # read the A/B variant
Liveforge.expose("onboarding_style")                           # where the player actually sees it
Liveforge.track("room_1_complete")                             # conversion for the experiment
```

## What works today

Updated as we build; only verified items are ticked.

- [x] Self-hosted Flagsmith with Experimentation in one command. The bootstrap is idempotent and seeds 3 environments and 5 flags (verified 5 times).
- [x] Runtime SDK:
  - identities and auto-traits (platform, `game_version`, `local_day`, …);
  - typed remote config;
  - cache, then live flags, with defaults that never block a frame;
  - batched, de-duplicated, retrying event delivery with an offline queue.
- [x] **End-to-end smoke test:** headless Godot gets live flags from the stack, and Flagsmith accepts its events (HTTP 202). The offline queue delivered an event saved by an earlier failed run.
- [x] Editor dock: one-click **Import local stack**, plus a live flag list with experiment status.
- [x] Inspector **Bind to Flagsmith**:
  - creates the Flagsmith feature (undoable, saved in the scene);
  - gives you a live slider that updates running builds;
  - verified live by `tools/admin_probe.ps1`.
- [x] **View as player:** personas are evaluated by Flagsmith through transient identities. **Play as** runs the game as that persona with forced variants; event tracking is off in previews.
- [x] **Experiments tab:**
  - chance to beat control, lift with 95% CI (forest plot), sample sizes;
  - verdicts follow Flagsmith's thresholds, with a sample-ratio-mismatch warning;
  - **Ship winner** behind a confirmation dialog.
- [x] **Export guard:** a file containing the admin key is left out of the build and the export fails. First-launch defaults are baked into the build.
- [x] **Typed codegen:** `Flags.player_speed()` and friends, generated from the real project.
- [x] **SDK-only public edge** for web builds: only identities, flags and events are reachable; admin and dashboard return 404 (verified).
- [x] **Live events at each player's local midnight, with no scheduler:**
  - the runtime sends a `local_day` trait, and a Flagsmith segment matches a range of days;
  - verified: Friday off, Saturday on with JSON content, Monday off;
  - personas preview both sides of the boundary.
- [x] Debug overlay (F10) and a preview badge.
- [x] **27 unit tests / 723 asserts** on Godot 4.7.2 (GUT), a real compile check of every script, and CI.
- [ ] *Patch Day* demo game · variant-blind bot crowd · Track 1 experiment
- [ ] `flagsmith-prove-it` Agent Skill with a measured token count

## Quickstart

You need Docker and Godot 4.7.

```bash
# 1. Start self-hosted Flagsmith (API + dashboard + Experimentation + HTTPS) and provision it
cd stack
docker compose up -d          # writes stack/.liveforge/credentials.json when ready

# 2. Open this folder in Godot 4.7 → Liveforge dock → "Import local stack"

# 3. (optional) end-to-end check from the command line
powershell -ExecutionPolicy Bypass -File tools/smoke.ps1   # Windows; prints PASS/FAIL
```

| URL | What's there |
|---|---|
| `http://127.0.0.1:8000` | Dashboard. Credentials are in `stack/.liveforge/credentials.json` |
| `https://localhost:8443` | HTTPS for web builds |

More: [stack/README.md](stack/README.md).

To use Liveforge in your own game, copy `addons/liveforge` into your project and enable the plugin. Asset Library packaging is in progress.

## How Flagsmith is used

| Flagsmith capability | What Liveforge does with it | Where |
|---|---|---|
| Self-hosted Flagsmith (Docker) | One-command stack plus bootstrap via the Admin API | [stack/](stack/) |
| Identities and traits | Every player is an identity. Auto traits drive segments: platform, `game_version` (SemVer), `local_day`, cohort | [liveforge.gd](addons/liveforge/runtime/liveforge.gd) |
| Feature flags and remote config | Typed getters (int/float/bool/String/Color/Vector/JSON), memoised per flag | [lf_util.gd](addons/liveforge/runtime/lf_util.gd) |
| Multivariate flags + Experimentation | `variant()` / `expose()` send `$flag_exposure` exactly like Flagsmith's JS SDK; `track()` sends conversions | [lf_events.gd](addons/liveforge/runtime/lf_events.gd) |
| Environments | Development / Playtest / Production, provisioned by the bootstrap | [bootstrap.py](stack/bootstrap/bootstrap.py) |
| Admin API | Editor tooling only; the admin key lives in EditorSettings, never in the project | [lf_dock.gd](addons/liveforge/editor/lf_dock.gd) |

Without Flagsmith there's nothing to evaluate. Liveforge has no flag engine, segment rules or statistics of its own: Flagsmith decides what every player gets and which variant wins.

## Architecture

```mermaid
flowchart LR
  subgraph editor["Godot editor"]
    dock["Liveforge dock"]
  end
  subgraph stack["Self-hosted Flagsmith · docker compose"]
    api["Flagsmith API + dashboard"]
    exp["Experimentation<br/>(Flagsmith-database warehouse)"]
    pg[("Postgres")]
    caddy["Caddy HTTPS"]
  end
  game["Game build<br/>Liveforge runtime"]
  skill["Agent Skill<br/>flagsmith-prove-it"]
  game -- "identities · flags (client key)" --> api
  game -- "$flag_exposure · events" --> exp
  dock -- "Admin API (editor-only key)" --> api
  skill -- "Flagsmith CLI" --> api
  api --- pg
  exp --- pg
  caddy --- api
```

Design choices:
- **No `_process` polling.** Refreshes run on one-shot timers with ±10% jitter (2 s in debug builds for live tuning, 60 s in release) and back off ×2 per failure.
- **Flag changes are diffed in O(n)** and only the changed bindings are touched.
- **Events go in batches of up to 500**, one request in flight, with full-jitter exponential backoff, in the same order and with the same rules as Flagsmith's JS SDK.

## Verification

- **Unit tests:** `tools/check.ps1` / `tools/check.sh` run the Godot import, GUT (13 tests, 659 asserts) and Python syntax checks. CI runs the same on every push.
- **End to end:** `tools/smoke.ps1` / `tools/smoke.sh` run headless Godot against the live stack and assert live flags plus an accepted event batch.
- **End to end in CI, on every push.** The `e2e` job:
  - starts the real self-hosted Flagsmith stack in GitHub Actions;
  - waits for the bootstrap;
  - runs the smoke test;
  - checks that the public SDK edge serves SDK calls and returns 404 for admin and dashboard requests.
- **Admin API:** `tools/admin_probe.ps1` creates a feature, sets a live value, reads it back through the SDK, then generates typed accessors from the real project and compiles them.

## For judges

*(This section fills in with evidence as features land. Every claim links to code, a test, or a timestamp in the video.)*

| Criterion | Evidence |
|---|---|
| Use of Flagsmith | [How Flagsmith is used](#how-flagsmith-is-used) |
| Track 3 · Self-hosted Flagsmith | [stack/](stack/): one command, verified bootstrap |
| Track 3 · Integrations and plugins | [addons/liveforge](addons/liveforge/): Godot editor plugin + runtime |
| Track 3 · Developer tools | Liveforge dock *(Bind to Flagsmith in progress)* |
| Track 3 · Easy for others to reuse | [Quickstart](#quickstart) |
| Track 1 · Clear hypothesis | [PREREGISTRATION.md](experiments/onboarding/PREREGISTRATION.md) *(draft; binding once committed before traffic)* |
| Track 4 · Completes the whole job | *in progress* |

## Honest limits

- **Hackathon software, built in 84 hours.** The checklist above is the source of truth for what works.
- **The warehouse is for trial use.** Experiments use Flagsmith's Postgres "Flagsmith database" warehouse, which Flagsmith documents as meant for trying out experimentation. Production setups should connect ClickHouse or Databricks.
- **No real-time push.** Flagsmith's streaming is Enterprise-only, so Liveforge polls: 2 s in debug builds, 60 s in release.
- **Bot traffic is simulated and labelled as such.** The Track 1 experiment uses bot players as its primary cohort and reports real humans separately.

## Project map

```
addons/liveforge/runtime   Liveforge autoload, event queue, settings, pure helpers
addons/liveforge/editor    Editor dock
stack/                     docker compose (Flagsmith 2.295 + Postgres + Caddy) and bootstrap
demo/                      smoke scene; Patch Day (coming)
experiments/onboarding/    Track 1 pre-registration, results, analysis
test/                      GUT unit tests
tools/                     check and smoke scripts
```

## Built with

- **GDScript:** the addon, editor tooling and game. It needs no native plugins and exports to web.
- **Python standard library:** the bootstrap, run inside Docker, so users install nothing but Docker.
- **Docker Compose and Caddy.**
- **GUT** for tests.

AI coding assistants (Claude Code) were used during development. Every design decision and wire format is documented in [API_NOTES.md](API_NOTES.md), and the team can explain all of it.

## License

[MIT](LICENSE). Flagsmith is BSD-3-Clause. GUT (`addons/gut`) is MIT.
