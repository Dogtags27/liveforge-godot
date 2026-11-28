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
- **`flagsmith-prove-it`:** an Agent Skill that takes a coding agent from hypothesis to a decided experiment using the Flagsmith CLI, with human gates at plan, start and ship. *(Track 4. [Skill](skills/flagsmith-prove-it/), [measurements](docs/TRACK4_SKILL.md).)*
- **One pre-registered experiment** in the demo game *Patch Day*: tutorial vs learn-by-doing, with a concurrent A/A check. *(Track 1. [Pre-registration](experiments/onboarding/PREREGISTRATION.md), [analysis](experiments/onboarding/ANALYSIS.md).)*

## Track 1 result at a glance

| | Control (guided panel) | learn_by_doing |
|---|---|---|
| Room-1 completion (primary) | 319 / 365 = **87.4%** | 322 / 323 = **99.7%** |
| Flagsmith | | lift **+14.1%** (95% CI +9.6% to +18.6%), chance to beat control **> 99.99%** → **win** |
| Guardrail `room_1_time` (completers) | 5.97 s | 8.07 s → **breached** (≈ 100% likely slower) |
| Guardrail `quit_before_room_1` | 12.6% | 0.3% → holds |
| A/A check on the same traffic | | lift +1.2% (CI crosses 0), chance 72% → inconclusive, as expected |
| Sample-ratio check | | p = 0.109 (computed locally; Flagsmith 2.295.2 returns null) |

**Decision under the pre-registered rule: keep control.** A breached guardrail vetoes a win.

- **Traffic:** 700 variant-blind bot sessions on the real build. No humans yet.
- **Where the effect comes from:** the whole completion gain is novice players who quit at the text wall.
- **Read further:** [ANALYSIS.md](experiments/onboarding/ANALYSIS.md) covers the trade-off, a flaw we found in our own guardrail, and the deviations.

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

- [x] Self-hosted Flagsmith with Experimentation in one command. The bootstrap is idempotent and seeds 3 environments, 7 flags and a live-event segment.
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
  - verdicts follow Flagsmith's thresholds and each metric's direction, with a sample-ratio-mismatch warning;
  - **Ship winner** applies the pre-registered rule: a breached guardrail vetoes a win and an SRM blocks any decision. It sits behind a confirmation dialog.
- [x] **Export guard:** a file containing the admin key is left out of the build and the export fails. First-launch defaults are baked into the build.
- [x] **Typed codegen:** `Flags.player_speed()` and friends, generated from the real project.
- [x] **SDK-only public edge** for web builds: only identities, flags and events are reachable; admin and dashboard return 404 (verified).
- [x] **Live events at each player's local midnight, with no scheduler:**
  - the runtime sends a `local_day` trait, and a Flagsmith segment matches a range of days;
  - verified: Friday off, Saturday on with JSON content, Monday off;
  - personas preview both sides of the boundary.
- [x] Debug overlay (F10) and a preview badge.
- [x] **78 unit tests** on Godot 4.7.2 (GUT), a real compile check of every script, and CI.
- [x] ***Patch Day*** demo game: 4 rooms, enemies, sound and a results screen ([live-ops in Patch Day](#live-ops-in-patch-day)). Kenney CC0 art; the sound is synthesised in code.
  - **Rooms:** room 1 (the experiment), then *Bat Lanes*, *The Gallery* and *Warden's Keep*.
  - **Enemies:** patrolling bats, a chasing slime, casters that fire telegraphed bolts, and a charging Warden whose wall slams burst into a ring of bolts.
  - **Home screen:** a living dungeon panorama, a Minecraft-style splash line, Play and your stats.
  - **Story:** short, skippable slides between rooms, with cartoon voices made with Gradium.
  - **Stars:** three per room (clear it, beat the par time, take no hits). Timed spikes, a pause menu, and nothing auto-starts.
  - **Plays on phones (web, landscape):**
    - a floating stick and a DASH button (multi-touch), with a pause button;
    - pause → Resume (3-2-1 countdown) / Restart room / Sound / Full screen / Home, and auto-pause when the app loses focus or the phone turns upright;
    - a "Play full screen?" offer with landscape lock and keep-awake; on iPhone, an Add to Home Screen tip;
    - installable as a full-screen landscape web app, with vibration on hits on Android.
- [x] **Variant-blind bot crowd:** headless Godot players with committed behaviour profiles. They never read flags; they only read on-screen text.
- [x] **Track 1 experiment run:** pre-registered, A/A on the same traffic, guardrails, and the decision rule applied ([analysis](experiments/onboarding/ANALYSIS.md)).
- [x] **`flagsmith-prove-it` Agent Skill:** rehearsed end to end, then used to start the real experiment.
  - **Same job, same model:** 3.4× fewer tokens than without the skill (764k vs 2.62M), with no variant served before start ([TRACK4_SKILL.md](docs/TRACK4_SKILL.md)).
- [ ] Public web build for human players (needs hosting)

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

## Live-ops in Patch Day

Everything below changes from the Flagsmith dashboard while people play, with no new build.

| In the game | Flagsmith | Verified |
|---|---|---|
| Rooms 2–4 reach 50% of players first; the team always sees them | `new_rooms`, off by default. Segments `new_rooms_rollout` (percentage split 50) and `testers` (`cohort` in `dev,preview`) turn it on | 94 of 200 test identities in the rollout; testers always in |
| Pull a broken room, or reorder rooms mid-run | `room_order` JSON, re-read at every room transition | live: `["keep","hall"]` skipped The Gallery |
| Ship a new map | `room_layouts` JSON (11 × 20 characters). It is validated: borders, one start and one portal, every crystal reachable. A bad layout falls back to the built-in one | live: a dashboard layout replaced Bat Lanes |
| Tune enemies while someone is in the room | `room_tuning` JSON, clamped to safe ranges, with an in-game patch note | live: fire interval 2.2 → 1 s reached a running room in about 1 s |
| Returning players get hard mode | `difficulty`; the `veterans` segment matches trait `runs_completed` ≥ 1, which the game sends after a full run | live: the second run came back "hard" |
| Heart potions on or off | `heart_pickups` | unit tests |
| Home-screen splash lines | `splash_texts` JSON. Lines that would teach room 1 (goal or control words) are dropped | unit tests |
| Story slides on or off | `story_enabled`: a kill switch, and a ready experiment (does the story raise run completion?) | live flow check |
| Par time for each room's time star | `room_tuning.<room>.par_time`, clamped | unit tests |
| Weekend event at each player's own midnight; double score | `live_event` (segment on trait `local_day`), using its `crystal_multiplier` | live, on both sides of the boundary |
| Onboarding A/B test with an A/A check | `onboarding_style`, `aa_check`, Experimentation | [ANALYSIS.md](experiments/onboarding/ANALYSIS.md) |

**Events for the next experiments:**
- `room_complete` (value = room number);
- `death` (value = room number);
- `run_complete` (value = total seconds).

For example: do heart potions raise run completion?

**QA without playing:**
- `res://test/visual/room_preview.tscn -- --room=keep` renders a room with its enemies awake.
- `res://test/visual/flow_check.tscn` drives the real game through every room against Flagsmith and prints what it served.

## How Flagsmith is used

| Flagsmith capability | What Liveforge does with it | Where |
|---|---|---|
| Self-hosted Flagsmith (Docker) | One-command stack plus bootstrap via the Admin API | [stack/](stack/) |
| Identities and traits | Every player is an identity. Auto traits drive segments: platform, `game_version` (SemVer), `local_day`, cohort | [liveforge.gd](addons/liveforge/runtime/liveforge.gd) |
| Feature flags and remote config | Typed getters (int/float/bool/String/Color/Vector/JSON), memoised per flag | [lf_util.gd](addons/liveforge/runtime/lf_util.gd) |
| Multivariate flags + Experimentation | `variant()` / `expose()` send `$flag_exposure` exactly like Flagsmith's JS SDK; `track()` sends conversions | [lf_events.gd](addons/liveforge/runtime/lf_events.gd) |
| Segments: percentage split, `IN`, numeric traits | Staged rollout of new content (50%), a testers segment, and a `veterans` segment fed by a gameplay trait | [bootstrap.py](stack/bootstrap/bootstrap.py), [main.gd](demo/patch_day/main.gd) |
| JSON remote config | Room order (a kill switch), whole room layouts and enemy tuning, validated and clamped so dashboard typos can't break the game | [rooms.gd](demo/patch_day/rooms.gd) |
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

- **Unit tests:** `tools/check.ps1` / `tools/check.sh` run the Godot import, a compile check of every script, GUT (57 tests, 8,953 asserts) and Python syntax checks. CI runs the same on every push.
- **Experiment numbers:**
  - `tools/fetch_results.py` saves Flagsmith's raw results.
  - `experiments/onboarding/analyze.py` reproduces the secondary tables, and reproduces Flagsmith's exposure and conversion counts exactly from the session log.
- **End to end:** `tools/smoke.ps1` / `tools/smoke.sh` run headless Godot against the live stack and assert live flags plus an accepted event batch.
- **End to end in CI, on every push.** The `e2e` job:
  - starts the real self-hosted Flagsmith stack in GitHub Actions;
  - waits for the bootstrap;
  - runs the smoke test;
  - checks that the public SDK edge serves SDK calls and returns 404 for admin and dashboard requests.
- **Admin API:** `tools/admin_probe.ps1` creates a feature, sets a live value, reads it back through the SDK, then generates typed accessors from the real project and compiles them.

## For judges

Every claim links to code, a test or a data file.

| Criterion | Evidence |
|---|---|
| Use of Flagsmith | [How Flagsmith is used](#how-flagsmith-is-used) |
| Track 3 · Self-hosted Flagsmith | [stack/](stack/): one command, idempotent bootstrap; CI starts the real stack on every push ([ci.yml](.github/workflows/ci.yml)) |
| Track 3 · Integrations and plugins | [addons/liveforge](addons/liveforge/): Godot editor plugin + runtime SDK |
| Track 3 · Developer tools | Dock, inspector Bind with live tuning, view-as-player, typed codegen, results with Ship winner, export guard |
| Track 3 · Easy for others to reuse | [Quickstart](#quickstart); MIT; GDScript only, so it exports to web |
| Track 1 · Clear hypothesis | [PREREGISTRATION.md](experiments/onboarding/PREREGISTRATION.md): committed in `7acc6e0` before any experiment existed |
| Track 1 · Real Flagsmith experiment | Experiments 2 and 3 in Flagsmith; raw payloads in [results.json](experiments/onboarding/results.json) and [aa_results.json](experiments/onboarding/aa_results.json) |
| Track 1 · Honest analysis | [ANALYSIS.md](experiments/onboarding/ANALYSIS.md): the variant wins, but a guardrail veto keeps control; deviations and limits are listed |
| Track 4 · Completes the whole job | [SKILL.md](skills/flagsmith-prove-it/SKILL.md) (10 phases, human gates); [rehearsal](docs/track4-rehearsal.md) to `complete`; the real run's [audit log](experiments/onboarding/prove-it-audit/) |
| Track 4 · Token count | [TRACK4_SKILL.md](docs/TRACK4_SKILL.md): measured from the run's transcript |

## Honest limits

- **Hackathon software, built in 84 hours.** The checklist above is the source of truth for what works.
- **The warehouse is for trial use.** Experiments use Flagsmith's Postgres "Flagsmith database" warehouse, which Flagsmith documents as meant for trying out experimentation. Production setups should connect ClickHouse or Databricks.
- **No real-time push.** Flagsmith's streaming is Enterprise-only, so Liveforge polls: 2 s in debug builds, 60 s in release.
- **Bot traffic is simulated and labelled as such.** The Track 1 experiment uses bot players as its primary cohort and reports real humans separately.

## Project map

```
addons/liveforge/runtime   Liveforge autoload, event queue, settings, pure helpers (verdicts, SRM, decision rule)
addons/liveforge/editor    Dock, inspector Bind, results panel, codegen, export guard
stack/                     docker compose (Flagsmith 2.295 + Postgres + Caddy) and bootstrap
demo/                      smoke scene; Patch Day demo game (+ bot driver)
bots/                      bot crowd orchestrator (crowd.py)
experiments/onboarding/    Track 1 pre-registration, bot model, results, analysis
skills/flagsmith-prove-it  Track 4 Agent Skill
test/                      GUT unit tests and the compile check
tools/                     check, smoke, admin probe, results fetch, web export, public edge
```

## Built with

- **GDScript:** the addon, editor tooling and game. It needs no native plugins and exports to web.
- **Python standard library:** the bootstrap (run inside Docker, so users install nothing but Docker), the bot crowd orchestrator, the results fetch and the analysis, and the skill's state helper.
- **Docker Compose and Caddy.**
- **GUT** for tests.
- **Gradium** text-to-speech for the story voices: `tools/make_voices.py`, which generates the lines once and commits them as WAVs, so the game needs no network for them.
- **Press Start 2P** font (SIL OFL), in `demo/patch_day/art/fonts/`.

AI coding assistants (Claude Code) were used during development. Every design decision and wire format is documented in [API_NOTES.md](API_NOTES.md), and the team can explain all of it.

## License

[MIT](LICENSE). Flagsmith is BSD-3-Clause. GUT (`addons/gut`) is MIT.
