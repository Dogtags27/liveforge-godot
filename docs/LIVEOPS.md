# Live-ops in Patch Day, and how Flagsmith is used

The detail behind the README: what every Flagsmith feature does in the demo game, the architecture, and how it is verified.

## Live-ops in Patch Day

Everything below changes from the Flagsmith dashboard while people play, with no new build.

| In the game | Flagsmith | Verified |
|---|---|---|
| Rooms 2–4 reach 50% of players first; the team always sees them | `new_rooms`, off by default. Segments `new_rooms_rollout` (percentage split 50) and `testers` (`cohort` in `dev,preview`) turn it on | 94 of 200 test identities in the rollout; testers always in |
| Pull a broken room, or reorder rooms mid-run | `room_order` JSON, re-read at every room transition | live: `["keep","hall"]` skipped The Gallery |
| Ship a new map | `room_layouts` JSON: 11 rows of 20 to 80 characters (wider than 20 scrolls with the hero). It is validated: borders, one start and one portal, every crystal reachable (boost pads are one-way), and a reachable lever for any gates. A bad layout falls back to the built-in one | live: a dashboard layout replaced Bat Lanes |
| Tune enemies (and boost pads) while someone is in the room | `room_tuning` JSON, clamped to safe ranges, with an in-game patch note | live: fire interval 2.2 → 1 s reached a running room in about 1 s |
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
