# Build progress log

Living log so any session (or teammate) can pick up where the last one stopped. Newest first. Gates and owners are in [PLAN.md](../PLAN.md) §7.

## Status by stage

| Stage | Gate | State |
|---|---|---|
| 1 | First flag read in a running game; event accepted (202) | ✅ Fri Nov 27: `tools/smoke.ps1` PASS, CI green |
| 2 | Pre-registration committed; A/A run with bots | ✅ Fri Nov 27: `7acc6e0` (06:32 UTC); the A/A ran concurrently on the same traffic and came back inconclusive, as expected |
| 3 | Real experiment running (bots + humans) | ✅ bots: 700 sessions, 688 exposed, stopping rule met. Humans: need the public edge (ping list) |
| 4 | Every core wow works | ✅ addon and game; the inspector Bind UI still needs one human click-through |
| 5 | Feature freeze; decision shipped | 🚧 rule says **keep control** (guardrail veto); `complete` waits for a human in the editor |
| 6 | Video uploaded | ⏳ needs the team (recording) |
| 7 | Submit | ⏳ needs the team (form) |

## Addon features, all verified on Godot 4.7.2

| Feature | Verified by |
|---|---|
| Runtime SDK: typed getters, cache → live → defaults, events with retry and offline queue, bindings | 27 GUT tests; `tools/smoke.ps1` PASS against the live stack |
| Dock: Import local stack, live flag list | headless editor boot, no errors |
| Inspector **Bind to Flagsmith** and live tuning | `tools/admin_probe.ps1` (create feature → set value → SDK serves it) |
| Experiments tab: hero tiles, forest plot, table, SRM warning, guardrail-aware **Ship winner** (`U.decide`) | verdict and decision unit tests, including the real experiment's shape; a live click-through still needs a human |
| View as player: personas, Play as, forced variants, events off in preview | live run: forced `learn_by_doing`, 0 events sent |
| Export guard (admin-key leak = skipped file + failed export) and baked defaults | unit tests |
| Debug overlay (F10) and preview badge | parse and boot checked; a visual check comes with the game |
| Typed codegen `Flags.<name>()` | unit tests, plus a live probe that generates and compiles from the real project |
| SDK-only public edge (Caddy :8090) | local allow-list test: SDK 200/202; admin, dashboard and DELETE 404 |
| Web export preset and `tools/export_web.ps1` | templates installed (SHA512 verified); export runs once the game's main scene lands |

## Log

### Sun Nov 29
- **Bigger, harder rooms 2–4** (room 1, the Track 1 experiment room, is unchanged):
  - Each room runs three screens wide (60 × 11) in three chambers. The camera follows the knight with a dead zone and look-ahead, and a minimap shows crystals, the portal, gates and checkpoints.
  - New layout markers: `>` / `<` boost pads (one-way lanes), `D` / `d` gates and `L` levers (a pull flips every gate), and `F` checkpoints (the respawn point, restoring the gates as they were).
  - Enemies wake as the knight comes near; casters only aim within about a screen.
  - `room_tuning.<room>.boost_speed` is a new live-tunable number.
  - The validator handles 20 to 80 columns, one-way pads and levers. A unit test proves the built-in rooms can't soft-lock the player, and a play test drives the real rooms headless.

### Sat Nov 28
- **Public demo on one EC2 server:**
  - `play.` serves the game.
  - `/live/` is the Live Ops dashboard: live usage, the A/B test, and clamped, rate-limited game controls.
  - `dash.` is the Flagsmith dashboard, with a judge login that can change flags but not delete.
  - `api.` is the SDK-only edge.
  - The laptop's data was migrated.
  - In-game Settings → Live Ops dashboard opens it in a new window; a change there refreshes the game's flags at once.
- **Addon for everyone:**
  - `addons/liveforge/AGENTS.md`.
  - A headless CLI (`cli.gd`: status, flags, codegen, create, set, experiments, check).
  - `release.yml` builds `liveforge-<version>.zip` from the addon alone, and a leak check fails on keys or any non-local server URL.
- **Editor dock:**
  - A connection pill, inline flag edits (locked for flags in an experiment), toasts, and empty, offline and no-admin-key states.
  - Fixed: experiment results never rendered (the response is wrapped in `results`).
- **Skill:**
  - Install docs.
  - 9 stdlib tests for `state.py` in CI.
  - [Draft upstream PR](upstream-skill-pr.md) for Flagsmith/flagsmith-cli #67.

### Fri Nov 27 (late evening IST)
- **Phones (web, landscape):**
  - **Controls:** a floating stick plus DASH (multi-touch), and a pause button.
  - **Pause:** RESUME with a 3-2-1 countdown, RESTART ROOM, Sound, Full screen and Home. It auto-pauses on focus loss or when the phone turns upright, with a "turn your phone sideways" screen.
  - **Full screen:** the offer locks landscape and keeps the screen awake. iPhone gets an Add to Home Screen tip.
  - **Installable web app:** full screen, landscape, with the game's icon and name and a branded loader. Haptics on Android.
  - **Room 1 on touch:** touch wording in both onboarding styles (keyboard text unchanged, tested).
- **Checked:**
  - `test/visual/touch_check.tscn` sends real touch events through the game: tap starts, the stick moves, DASH dashes, pause pauses, 3-2-1 resumes, restart works. All pass.
  - The web export boots in headless Edge at 844×390 (iPhone landscape) with no page errors.
  - The manifest says fullscreen + landscape.

### Fri Nov 27 (evening IST)
- **Game UX pass:**
  - **Home screen:** a living dungeon panorama, a 3D pixel logo, a Minecraft-style splash line (live via `splash_texts`, filtered so it can't teach room 1), Play / Stats / Sound / Quit, and stats for returning players.
  - **Story slides:** before each room, shown once per device and skippable. They have portraits and typewriter text, and five cartoon voices made with Gradium.
  - **Between rooms:** a ROOM CLEARED card with three stars and a NEXT button; nothing auto-starts.
  - **End:** a DUNGEON FIXED card with room medallions.
  - **Also:** a pause menu (Esc / P), timed spikes, par times (`room_tuning.par_time`), and the `story_enabled` flag.
  - **Checked:** every screen rendered and reviewed. The full flow passes headless as a new player (every story, every NEXT) and as a returning veteran (stories skipped, hard mode).

### Fri Nov 27 (afternoon IST)
- **Patch Day grew to 4 rooms** after room 1, which is unchanged:
  - *Bat Lanes*: patrol timing;
  - *The Gallery*: casters fire telegraphed bolts, with pillars as cover;
  - *Warden's Keep*: a charging boss whose wall slams burst into a bolt ring.
  - Sound is synthesised in code (no files).
- **Six new Flagsmith features and three segments** are seeded by the bootstrap and verified live:
  - `new_rooms` staged rollout (50%; testers always);
  - `room_order` kill switch and reorder;
  - `room_layouts` live maps, validated;
  - `room_tuning` live, with patch notes;
  - `difficulty` via the `veterans` segment on `runs_completed`;
  - `heart_pickups`.
- **Runtime bug fixed:**
  - Traits set while an identities request was in flight were dropped when it succeeded. `runs_completed` never reached Flagsmith, and `cohort=human` would have been lost too.
  - Fixed with `U.settle_traits`, with tests, and verified live (the veterans segment now matches).
- **QA scenes:**
  - `test/visual/room_preview.tscn`, to render a room;
  - `test/visual/flow_check.tscn`, to drive the whole game against Flagsmith.
- **Your two changes, seen in the working tree:**
  - `stack/env.example` → `.env.example`: CI and docs now point at the new name. My permissions can't read `.env*` files, so please commit the rename yourself.
  - The Import local stack key in `project.godot`: left uncommitted, because it's specific to your machine.

### Fri Nov 27 (midday IST)
- **Track 1 ran:**
  - The `flagsmith-prove-it` skill started experiments 2 (onboarding) and 3 (A/A) in Development: phases 0–7, two jobs, no failed step.
  - **Skill run cost:** 17 tool calls in 3 min; 597k input tokens (557k of them cache reads) and 17k output.
  - The bot crowd played 700 sessions in 242 s, with 0 event failures.
- **Result:**
  - learn_by_doing wins on completion: 87.4% → 99.7%, chance > 99.99%.
  - It breaches the `room_1_time` guardrail (+2.1 s per completer).
  - The pre-registered rule says keep control.
  - The A/A was inconclusive, and SRM p = 0.109.
  - Write-up: [ANALYSIS.md](../experiments/onboarding/ANALYSIS.md).
- **Bug found while analysing:**
  - The editor double-flipped `chance_to_win` for lower-is-better metrics, so it would have shown "Guardrail holds" here.
  - Fixed in `3d6a4d5`, with tests.
  - It added `U.decide` (primary + guardrail veto + SRM block), which Ship winner now uses.
- **Flagsmith semantics noted:** Mean counts exposed identities without the event as 0.
- **Track 4 measured, like-for-like** (new features in Playtest, same model):
  - with the skill: 764k tokens, 20 tool calls, 3:05;
  - without it: 2.62M tokens, 38 tool calls, 6:32.
  - The no-skill run created its experiment with `experiment_rollout.enabled: true`, as Flagsmith's coding-agent docs show, and served the variant for about 85 s before start ([draft issue](upstream-issue-rollout.md)).
- **Liveforge fix:** `variant()` now serves nothing for a disabled flag.
- **Live event in Patch Day:**
  - the event name shows on the title screen, and the banner after room 1;
  - verified on both sides of the `local_day` boundary.
- **Playtest leftovers:** experiments 4 and 5 (baseline) and 6 and 7 (run 3) are left running; they get no traffic.

### Fri Nov 27
- **Stage 1 done:** stack, runtime, dock and tests. Smoke test PASS; CI green on GitHub.
- **Inspector:** Bind to Flagsmith, live tuning, and the editor Admin API client. Verified live.
- **Parse check:** CI now has a real parse check. `--import` and `--check-only` miss errors, so a headless project scene compiles every script with `can_instantiate()`. Verified that it fails on a broken script.
- **Editor tooling:**
  - Experiments tab with Ship winner.
  - View as player.
  - Export guard.
  - Overlay.
  - Typed codegen.
- **Web:** SDK-only edge, web export pipeline, and web templates.
- **Fixes:**
  - `localhost` → `127.0.0.1`, because Godot resolves `localhost` to IPv6 and Docker listens on IPv4 only.
  - The colour round-trip test allows 8-bit quantisation.

## Needs a human (ping list)

1. ~~Public edge and web hosting~~ done: the game is live at https://play.maplestreettax.site (see the Sat Nov 28 log).
2. **Tag the first release** when you're happy with it: `git tag v0.1.0 && git push origin v0.1.0`. `release.yml` then attaches `liveforge-0.1.0.zip` to the GitHub release.
3. **One-minute UI check** in the Godot editor: open the project, select the Boss node in `demo/patch_day`, use the inspector's Liveforge panel to **Bind** a property, drag the live slider, and watch the running game change. Headless runs can't click the inspector.
4. ~~Push to GitHub~~ done; CI runs on every push.
5. **The Track 1 decision (the video moment):**
   - Open the Liveforge dock → Experiments tab → "Onboarding: learn by doing vs guided" and press **Ship winner…**.
   - The dialog applies the pre-registered rule and offers **Keep control**, because of the `room_1_time` guardrail breach.
   - Confirming calls Flagsmith `complete` with rollout decision = control. It can't be undone.
   - Do the same for the A/A ("Keep control").
6. **T1 screenshots** (the form allows 3), from the Flagsmith dashboard at `http://127.0.0.1:8000` → project Patch Day → Development → Experiments. Login is in `stack/.liveforge/credentials.json`.
   - the results table for experiment 2;
   - the exposures chart;
   - the A/A results.
7. **Sunday:**
   - Record the video (≤ 2:55).
   - Fill the submit form (SUBMISSION.md).
   - Post the web build in Discord for the human cohort.
8. ~~Rename `stack/env.example` → `stack/.env.example`~~ done by you; CI and docs updated.
9. **Optional:** file the upstream SRM issue ([draft](upstream-issue-srm.md)).
