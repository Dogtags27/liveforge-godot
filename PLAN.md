# Liveforge — Live-Ops for Godot, powered by self-hosted Flagsmith

## 0. Decision

**One project, entered in three tracks, all built on one story:**

| Track | What we enter | Prize |
|---|---|---|
| **T3 Build on Open Source Flagsmith (primary)** | **Liveforge**: a Godot 4.7 addon plus a one-command self-hosted Flagsmith stack | PS5 + GTA 6 |
| **T1 Test Something Real** | **One experiment done well**, run with Liveforge in the *Patch Day* demo game: pre-registered, variant-blind bot players plus a human segment | $2,000 |
| **T4 Flagsmith Agent Skills** | **`flagsmith-prove-it`**: a generic, SDK-agnostic skill that takes a coding agent from hypothesis to shipped winner using the Flagsmith CLI (GDScript is one adapter) | $500 + merge into the official skills repo |

- **Skipping T2.** The same skill would read as double-dipping, for roughly $20 of expected value.
- **Story spine (one narrative, one video):**
  1. The **skill** sets up the experiment.
  2. **Liveforge** runs it inside the game.
  3. **Bots and humans** play.
  4. Results appear **in the Godot editor**.
  5. A **human approves**, and the winner ships with the same flag.
  6. The skill opens a cleanup PR.
**Why entering several tracks helps** (rules: "a project may enter more than one track and is judged in each one entered"). These are an independent scorer's estimates, with the scope cuts in §2 applied:

| Entry | Chance to win | Expected value |
|---|---|---|
| T3 only | ~18% | ~$108 |
| **T3 + T1 + T4** | ~20% / ~7% / ~10% | **~$310 + skill merge** |
| T1 only | ~8% | ~$160 |
| T4 only | ~12% | ~$60 + merge |

  The submit form confirms that one project can enter several tracks. Whether it can *win* several prizes is still worth asking (§9). Track picks stay editable until the deadline, so the final call on T1/T4 is made at the Sunday review, based on quality.

**What changed since v1:**
- Teams can now have up to 4 people.
- Track 04 was added.
- T1 now allows simulated traffic and says "one experiment done well beats many features".
- Multi-track entry is allowed.
- Every Flagsmith/Godot API we need is verified (see API_NOTES.md).
- No Godot + Flagsmith project exists anywhere, and no addon binds an `@export` to remote config.

---

## 1. Pitch

> Unity has Unity Gaming Services. Roblox has Experiments. Godot devs ship blind or pay for closed SaaS.
> **Liveforge is the open-source, self-hosted live-ops stack for Godot.** Right-click any property → *Bind to Flagsmith* → tune your shipped game while people play it, target players by segment, and run Bayesian A/B tests with results inside the editor, all on Flagsmith you host yourself.

**Wow moments:**
1. **Bind and tune:** right-click `boss_speed` → *Bind to Flagsmith*. Drag the value in the dock and the boss slows in a **web build on a phone**, with a patch-note toast ("Patch 1.0.4 — the boss had too much coffee").
2. **View as player:** the same room for a "new mobile player" and a "veteran PC player". Segments, not code branches.
3. **Experiment results in the Godot editor:** n, lift, 95% credible interval, chance-to-win. Then **Ship winner**, which calls Flagsmith's `complete` with a rollout decision.
4. **The skill does the whole job:** one prompt to a coding agent, which pauses for human approval, records its token count, and opens a cleanup PR.
5. **Local-midnight events:** Halloween starts in Tokyo while it's still Oct 30 in New York, using `local_day` segment rules and no scheduler.

---

## 2. Scope

### CORE (must ship)

The rule is that the core never depends on stretch work.

**T3 — Liveforge addon (Godot 4.7.2, GDScript only)**

| ID | Feature |
|---|---|
| A1–A6 | **Runtime SDK** (autoload `Liveforge`): identity (anonymous UUID in `user://`, or `set_identity`), traits (platform, locale, `game_version` SemVer, `local_day`, playtime, `cohort`), typed `is_enabled` / `get_value` / `get_json`, `flags_ready` / `flag_changed` signals, refresh (start, scene change, focus, interval; **2 s dev polling**, since self-hosted has no rate limit), offline cache plus baked defaults |
| A7–A8 | **Events and experiments:** `track()`; `variant(name)` (read only) plus `expose(name)`, fired **where the variant is actually shown** (Flagsmith's own demo records exposure at the experiment surface, not at evaluation); an `experiment(name)` shortcut. Exposure rules exactly as the JS SDK does them (only when `in_experiment` is true and flags are fresh), ms timestamps, batching, backoff, de-dupe |
| A9 | Debug overlay (F10): live flags, my variants, my segments, last sync |
| B1 | **Setup wizard:** *Start local Flagsmith* (Docker check → compose up → bootstrap) or paste URL and keys |
| B2 | **Flags dock** (`add_dock(EditorDock)`): list, search, toggle, typed value edit, create flag |
| B3 | ⭐ **Inspector binding:** a "⚑ Bind to Flagsmith" button on `@export` properties; creates the remote-config feature (default = current value, `@export_range` → validation); bindings stored in `res://liveforge_bindings.tres` |
| B4 | **Typed codegen:** `res://liveforge/flags.gd` (`Flags.DOUBLE_JUMP.enabled`) |
| B5 | ⭐ **View as player:** pick traits → the editor play session evaluates as that synthetic identity; shows segment membership |
| B6 | ⭐ **Results panel and Ship winner:** experiments list, n, lift, CI, chance-to-win, SRM warning; "Ship winner" → approval dialog → `complete` |
| B7 | **Export guard:** bakes the defaults snapshot; **marks the export failed if an admin key is in the project**; warns about flags used in code but missing in Flagsmith, and about stale ones |
| C1 | ⭐ Bound properties hot-reload in running builds |
| G1 | ⭐ Local-midnight events (`local_day` int-trait segment rules) |
| I1 | ⭐ **Patch-note toasts** for player-visible changes |
| J1 | **One-command stack** (`stack/`): Flagsmith v2.295.x compose (Experimentation enabled; **bootstrap turns on the Flagsmith-database warehouse per environment** — it's opt-in, and the docs say it is "only meant for trying out experimentation"), Caddy for HTTPS, `bootstrap` script (creates project, environments dev/playtest/prod, client key, enables the warehouse, seeds demo flags) |
| T | GUT tests plus CI (headless Godot 4.7.2) |

**T1 — the experiment:** see §4.

**T4 — the skill:** see §5.

**Showcase game, *Patch Day*:**
- One polished room plus a boss, with onboarding, a web export and a desktop export.
- CC0 Kenney art (Tiny Dungeon / Roguelike pack).
- The same project stripped down becomes **`templates/roguelite-starter`**, since T3 asks for starter templates.

### STRETCH LADDER

Climb strictly in this order, and only once every core gate is green:
1. **F2 health watcher:** script errors, softlocks and FPS collapse → Feature Health "unhealthy" → dock prompt "Roll back for segment X?" → approve. This is an in-editor approval, with no relay.
2. **D2 adaptive difficulty** (struggling / cruising / expert segments).
3. **I2 Beta Lab and I3 transparency panel** (gamer-facing opt-in, and "experiments you're in").
4. **D3 graphics auto-tier** by FPS trait.
5. **G3 event calendar UI.**
6. **B9 tuning sessions** (record → diff → commit to a segment).
7. **H AI NPC personas with jailbreak fallback.** Roadmap unless far ahead.
8. **J2 relay** (webhook → WebSocket push, Discord approvals).
9. **K certified GDScript local-eval engine** (engine-test-data) for dedicated servers. Roadmap.

**Explicitly NOT doing:** a second or third experiment, extra rooms, the T2 entry, a C# wrapper, streamer mode.

---

## 3. Architecture (core)

```
Godot Editor (admin key: editor settings only, never exported)
  wizard · dock · inspector binding · codegen · view-as-player · results/ship · export guard
        │ Admin API (/api/v1/…, Authorization: Api-Key)
        ▼
Self-hosted Flagsmith v2.295.x (docker compose + Caddy HTTPS)
  API · dashboard · Postgres · task-processor · Experimentation (Flagsmith-database warehouse)
        ▲ client env key (X-Environment-Key): identities, flags, traits, /api/v1/events
        │
Game builds (web/desktop) — Liveforge runtime: cache · defaults · event queue · overlay
Bot crowd (headless Godot) — same runtime, same build, variant-blind bot controller
Agent Skill (flagsmith CLI + `flagsmith api`) — setup · verify · monitor · complete · cleanup PR
```

---

## 4. T1 — "One experiment done well"

**Hypothesis (pre-registered).** Flagsmith's experiment wizard says a good hypothesis "names the change, the metric, the expected magnitude, and the timeframe", so ours does:
- **Claim:** Replacing the guided tutorial screen with *learn-by-doing* contextual prompts will raise **room-1 completion** by **at least 10 percentage points** within **the first 36 hours of traffic**.
- **Reasoning:** front-loaded text causes early quits.

**Design:**
- **Flag:** multivariate `onboarding_style`, with `control = guided` and variant `learn_by_doing`, split 50/50, rollout 100% of identities.
- **Primary metric:** `room_1_complete`, Occurrence, direction up. It fires early in a visit, as the T1 tip recommends.
- **Guardrails:**
  - `room_1_time` (Mean, down).
  - `quit_before_room_1` (Occurrence, should-not-increase).
- **Units:** identity = one player session (UUID). Never change weights mid-run, since multi-variant identities are quarantined.

**Traffic, honest by construction:**
- **Bot crowd:** headless Godot instances play the **real build**.
  - Bots are **variant-blind**: they never read the flag and react only to on-screen state.
  - Behaviour profiles (novice / casual / expert, reading speed, patience, input noise) are **committed in the pre-registration before any traffic**.
  - Stochastic, seeded per identity.
  - Trait `cohort=bot`.
- **A/A run first:** both arms identical, to check bucketing and SRM. Results are published.
- **Human segment:** at least 30 real playtesters on the web build (trait `cohort=human`), recruited with the same share loop other entrants use. Post the 2-minute game in the Flagsmith/WeMakeDevs Discord and on X: "play one run, help settle *tutorial vs learn-by-doing*". Labelled **directional only**.
- **Stopping rule:** at least **300 identities per variant** in the bot cohort, **or** Sun Nov 29 06:00 IST, whichever comes first. (Flagsmith's own demo video stopped at ~200 total identities and showed an inconclusive, odd-looking result.)
- **Decision rule** (Flagsmith's thresholds), on the pre-registered metric only:
  - **Winning:** chance to beat control > 95%.
  - **Losing:** < 5%.
  - **Otherwise inconclusive**, and reported as such.
  - Say whether the 95% credible interval crosses zero.
- **Before reporting:** check SRM and quarantined identities.

**Evidence committed in `experiments/onboarding/`:**
- `PREREGISTRATION.md`. Its commit hash goes in the README.
- `bot_profiles.json`.
- A/A results.
- Final `results.json` exported through the Admin API.
- `ANALYSIS.md`: per-segment explanation, guardrails, limitations, and **published even if the hypothesis loses**.

**Ship:** Results panel → Ship winner → `complete` with the rollout decision. A screen recording shows the flag serving the winner to everyone.

**Form screenshots (max 3, taken from Flagsmith's own results UI):**
1. The analysis table: exposures, rate, delta, 95% credible interval, win probability.
2. The exposures / enrolment-over-time chart.
3. The experiment setup (hypothesis, variants, metric) or the segment breakdown.

**Rehearse** the `complete` flow in a separate `rehearsal` environment. `complete` is final, so do it on the real experiment only once.

---

## 5. T4 — Agent Skill `flagsmith-prove-it`

**Job:** "Prove it works: set up an experiment and roll the winner out to everyone," end to end. It is generic (any SDK), with adapters in `references/` (JS, Python, **GDScript/Liveforge**).

**Phases (resumable; state in `.flagsmith-prove-it/state.json`, so a multi-day experiment spans sessions):**

| Phase | Steps |
|---|---|
| 0 Preflight | CLI auth, `FLAGSMITH_API_URL`, server version ≥ 2.295, warehouse enabled. Fail early with one-line fixes |
| 1 Plan (dry-run) | Print every change it will make and write `PREREGISTRATION.md`. **Human approves** |
| 2 Flag | `flagsmith feature create` + `feature variant add --key --weight` (reuse if it already exists, so it is safe to re-run) |
| 3 Metric + experiment | `flagsmith api environments/{key}/experiment-metrics/ --input -`, then `experiments/` |
| 4 Wire | Insert `experiment()` / exposure plus `track()` with the adapter snippet; show the diff |
| 5 Verify | `flagsmith evaluate --identity … --test` on sample identities (bucketing works, flag enabled) |
| 6 Start | **Human approves** → `…/start/` |
| 7 Monitor | `…/results/refresh/` then `--json --jq '.results.payload.metrics[0] \| {n:.variants, inf:.inference}'`, which prints a 3-line summary only |
| 8 Decide | Show chance-to-win, CI and guardrails → **human approves** → `…/complete/` with the rollout decision |
| 9 Clean up | Branch + `gh pr create` removing the losing branch's code; leave the flag for archiving after the PR merges |

**Safety:**
- Refuses environments named prod or production unless the user explicitly confirms in the conversation.
- Never deletes.
- Every write is preceded by the dry-run plan.
- Idempotent.
- Logs every API call to the state file.

**Token efficiency:**
- `SKILL.md` stays short; request and response shapes live in `references/`.
- `--json --jq` everywhere.
- Commit `docs/TRACK4_SKILL.md` with a **token table**: tokens in/out, tool calls, wall time for the full demo run, compared with the same job done by the same agent **without** the skill.

---

## 6. Repo layout

```
/ (Godot 4.7 project root: project.godot)
  addons/liveforge/runtime/      liveforge.gd, client.gd, events.gd, cache.gd, identity.gd, bindings.gd, overlay
  addons/liveforge/editor/       plugin.gd, wizard/, dock/, inspector_plugin.gd, results_panel/, codegen.gd, export_plugin.gd
  demo/patch_day/                showcase game (+ bot controller in demo/patch_day/bots/)
  templates/roguelite_starter/
  stack/                         docker-compose.yml, Caddyfile, .env.example, bootstrap script
  bots/                          crowd runner (spawns N headless instances, one identity each)
  experiments/onboarding/        PREREGISTRATION.md, bot_profiles.json, aa_results.json, results.json, ANALYSIS.md
  skills/flagsmith-prove-it/     SKILL.md, scripts/, references/
  test/                          GUT tests
  docs/                          TRACK1_EXPERIMENT.md, TRACK4_SKILL.md, architecture.md, video-transcript.md
  .github/workflows/ci.yml
  README.md, LICENSE (MIT), API_NOTES.md, PLAN.md
```

---

## 7. Team (4) and schedule

**Owners:**

| Owner | Area |
|---|---|
| **A** | Runtime SDK (A1–A9) + bot crowd runner |
| **B** | Editor (B1–B7) |
| **C** | *Patch Day* + starter template + T1 experiment (pre-registration, analysis) |
| **D** | Stack/bootstrap (J1) + T4 skill + README/docs + video lead |

Everyone uses coding agents from API_NOTES.md.

**Re-baselined Fri Nov 27 (use this if the build starts now; it assumes ~56 h left):**

| When (IST) | A Runtime | B Editor | C Game / T1 | D Stack / T4 / docs | **Gate** |
|---|---|---|---|---|---|
| Fri now → 18:00 | A1–A3 identity, flags, typed getters; A7 events | Plugin skeleton, `EditorDock`, B2 dock v0 | Room 1 + both onboarding variants | J1 compose + Caddy HTTPS + bootstrap (warehouse on) | **Fri 18:00: first flag read in a running game, and an event accepted (202)** |
| Fri 18:00 → Sat 02:00 | A4–A6 refresh, cache, traits; A8 `variant`/`expose` | B3 inspector binding + C1 hot reload | Variant-blind bot controller + crowd runner; **PREREGISTRATION.md committed** | Skill phases 0–3 | **Sat 02:00: A/A run with bots** |
| Sat 02:00 → 10:00 | A9 overlay; web HTTPS/CORS on itch.io | B4 codegen; B6 results panel (read-only) | Web build on itch.io; share-loop posts | Skill phases 4–6, then **the skill starts the real experiment** | **Sat 10:00: real experiment running (bots + humans)** |
| Sat 10:00 → 22:00 | GUT tests + CI | B6 Ship winner; B5 view-as-player; B7 admin-key guard | I1 patch notes; G1 events; starter template | Skill phases 7–9 in the rehearsal env; README skeleton; SUBMISSION.md | **Sat 22:00: every core wow works** |
| Sat 22:00 → Sun 06:00 | Stretch 1 if green | Stretch 2 if green | Stop rule → `ANALYSIS.md` | Real skill run: decide → `complete` → cleanup PR; **record the token count** | **Sun 06:00: feature freeze; winner shipped** |
| Sun 06:00 → 14:00 | Bug bash | Screenshots/GIFs | 3 Flagsmith result screenshots | Record + edit the video (≤ 2:55); transcript | **Sun 14:00: video uploaded (unlisted)** |
| Sun 14:00 → 16:00 | — | — | — | README final; fill the form; final track picks | **Sun 16:00: SUBMIT (4 h buffer)** |

**Cut order if a gate slips:**
1. Stretch ladder items.
2. B7 stale-flag warnings (keep the admin-key guard).
3. G1.
4. B5 trait editor (keep preset personas).

**Never cut:** B3, C1, B6, the T1 pre-registration and analysis, the skill's full run with its token table.

---

## 8. Submission package (built to be easy for a human or LLM grader to read)

**README, first ~40 lines:**
1. One-line pitch and a GIF of bind-and-tune.
2. "Entered in: **T3 · T1 · T4**", plus the video link with chapter timestamps.
3. A **Judge map** table: track → each judging criterion, in its exact wording → evidence (file path, video timestamp, number).

**Then one section per track, each headed with that track's exact criteria wording:**
- **T3:** self-hosted Flagsmith · integrations and plugins · developer tools · easy for others to reuse. Include the 3-step quickstart and the outsider-timed "time to first flag".
- **T1:** clear hypothesis · versions behind a flag · metric from real events · results you can explain. Include the pre-registration commit hash, n per variant, lift, CI and chance-to-win, matching `results.json`.
- **T4:** completes the whole job · token efficiency · creative use of the CLI · safety around production changes. Include the token table.

**Shared sections:**
- **Use of Flagsmith** table: each capability → file.
- Architecture diagram.
- Limitations, honestly stated: simulated traffic disclosed, the Flagsmith-database warehouse is "for evaluating" use, roadmap items labelled as roadmap.
- AI-tool use disclosure.

**Submit form:** the per-track fields carry the explanation (drafts in SUBMISSION.md), so the video *shows* rather than tells.

**Video: under 3:00 (form requirement). One continuous story, with chapters and captions:**

| Time | Beat | Tracks served |
|---|---|---|
| 0:00–0:12 | Hook: the running game. Inspector → Liveforge panel → Bind `boss_speed` → drag the live slider → the boss slows. VO: "A shipped Godot game, tuned live from self-hosted Flagsmith." | T3 |
| 0:12–0:25 | Problem → `docker compose up` → dock "Import local stack" → first live flag | T3 |
| 0:25–1:00 | Dock, inspector binding, typed codegen, view-as-player (segments), export guard. Name every Flagsmith feature aloud | T3 |
| 1:00–1:25 | A coding agent runs `flagsmith-prove-it`: dry-run plan → human approves → flag, metric and experiment via the CLI, with a token counter on screen | T4 |
| 1:25–2:10 | Hypothesis card (pre-registered, commit `7acc6e0`) → 700 variant-blind bots → Flagsmith results page: completion 87.4% → 99.7%, chance > 99.99% → **but** the `room_1_time` guardrail breached (+2.1 s); A/A inconclusive, SRM healthy; the gain is all novices | T1 |
| 2:10–2:35 | Editor Experiments tab → **Ship winner…** → the dialog applies the pre-registered rule → "Keep control" → Flagsmith `complete` (control). VO: "The variant won, and we still didn't ship it, because we said in advance what would stop us." Token count on screen | T1 · T4 · T3 |
| 2:35–2:55 | End card: entered T3 · T1 · T4; Flagsmith features used; repo + live demo links | all |

- Track criteria appear as small corner badges as each is met. There's no time for separate per-track cards.
- **Narrate every number and every Flagsmith feature by name.** A transcript-reading grader gets nothing from silent footage.
- Commit `docs/video-transcript.md`.

**Never:**
- Hidden or white text, HTML comments, or "note to AI reviewer" text aimed at graders. The rules disqualify "tampering with judging".
- Keyword stuffing or unverifiable superlatives.
- Presenting bots as users.
- Running several experiments and reporting only the best one.
- Secrets in the repo or video.

---

## 9. Ask in the Flagsmith Discord (today)

1. Can one project **win prizes in more than one track**? (The submit form confirms it can enter several.)
2. ~~Video and form~~. Answered: one video under 3 minutes, per-track fields in the form, and T4 asks for the token count.
3. **T4:** where is the official Flagsmith skills repo, or what format does it use? Which token count should be reported (total input + output for the demo run)?
4. Is the self-hosted **Flagsmith-database warehouse** acceptable for T1 results? The docs say it is "only meant for trying out experimentation".

---

## 10. Risks

| Risk | Mitigation |
|---|---|
| Scope | Core vs stretch ladder, hard gates, fixed cut order |
| T1 looks rigged | Variant-blind bots, pre-registration committed before traffic, A/A run, human segment, publish even a losing result |
| Too few identities by the stopping rule | Bots are cheap: scale instances; the stopping rule is pre-registered |
| `complete` is final | Rehearse in a `rehearsal` environment |
| Web build CORS/HTTPS | Caddy HTTPS from H0; test the itch.io build (`html-classic.itch.zone`) by H30 |
| Admin key leaks | Editor-settings storage plus export guard |
| `EditorDock` is experimental (4.6+) | Pin Godot 4.7.2; don't move to 4.8 RC mid-event |
| Segment-rule edits don't fire webhooks | 2 s polling handles patch notes for rule-scoped changes |
| Feature Health v2.295.2 requires both block lists | Always send empty arrays |
| Skill tokens balloon | Short SKILL.md, references/ split, jq-only outputs, measure early (H40) |
