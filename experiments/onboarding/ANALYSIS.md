# Analysis: *Patch Day* onboarding experiment

> **Result:**
> - **Learn-by-doing wins on the primary metric.** Room-1 completion rose from 87.4% to 99.7%, and Flagsmith gives it a > 99.99% chance of beating control.
> - **It breaches a pre-registered guardrail.** Room-1 time rose by about 2.1 s per completer.
> - **Decision under the binding rule: keep control.** Guardrails veto a win.
>
> **Status:** the A/A check came back inconclusive, as it should, and the split is healthy, so the pipeline is trusted. The `complete` call (rollout decision = control) is left for a human in the Godot editor.

- **Pre-registration:** [PREREGISTRATION.md](PREREGISTRATION.md), binding from commit `7acc6e0` (2026-11-27 06:32:16 UTC), made before any experiment existed.
- **Raw results:** [results.json](results.json) and [aa_results.json](aa_results.json).
- **Session data:** [bot_sessions.csv](bot_sessions.csv), with the secondary tables in [secondary.json](secondary.json).
- **Agent Skill audit log:** [prove-it-audit/](prove-it-audit/).

## 1. What ran

| Item | Value |
|---|---|
| Engine | Flagsmith Experimentation, self-hosted v2.295.2, Flagsmith-database warehouse, Bayesian results |
| Environment | `Development` (project 1) |
| Experiment | **2**, "Onboarding: learn by doing vs guided". Feature `onboarding_style` (5), variant `learn_by_doing` (option 1), 50/50, 100% enrolled |
| A/A | **3**, feature `aa_check` (10), variant `b` (option 3), 50/50. It is exposed in the same call and never read by the game |
| Metrics | `room_1_complete` (2, occurrence, up, expect increase); guardrails `room_1_time` (3, mean, down, should not increase) and `quit_before_room_1` (4, occurrence, down, should not increase) |
| Created and started by | the [`flagsmith-prove-it`](../../skills/flagsmith-prove-it/) Agent Skill, phases 0–7: created 06:35:18 UTC, started 06:36:31 UTC |
| Traffic | 700 bot sessions (`cohort=bot`, model v2, variant-blind), run by `bots/crowd.py -n 700 -k 12` in 242 s right after the start |
| Results of record | experiment 2 as of **06:41:41 UTC**; A/A as of **06:43:55 UTC**. Both include every bot exposure: the counts match the session log one for one (§5.2) |
| Stopping rule | met: at least 300 identities per variant (365 / 323) |
| Human cohort | none yet. The public web build isn't hosted, so humans will be reported separately if they arrive |

## 2. Primary metric: room-1 completion (Flagsmith)

| Arm | Exposed identities | Completed room 1 | Rate |
|---|---|---|---|
| control (guided panel) | 365 | 319 | **87.4%** |
| learn_by_doing | 323 | 322 | **99.7%** |

| Flagsmith inference | Value |
|---|---|
| Relative lift | **+14.1%** |
| 95% credible interval | **+9.6% to +18.6%** (clear of zero) |
| Chance to beat control | **> 99.99%** (0.9999999995) |
| Verdict at Flagsmith's 95% / 5% thresholds | **Win** |

**Against the hypothesis** ("at least 10 percentage points"):
- The absolute gain is **+12.3 pp**, with a 95% interval of +8.8 to +15.8 pp. This interval is a Wald interval from §5, not from Flagsmith.
- The point estimate clears 10 pp, but the interval reaches just below it. So completion clearly rose, and by about the predicted amount, but "at least 10 pp" is not established at 95%.

## 3. Guardrails, SRM and the A/A check

| Check | Control | learn_by_doing | Flagsmith | Result |
|---|---|---|---|---|
| `room_1_time` (Mean, seconds, lower is better) | 5.22 | 8.05 | lift +54.2%, 95% CI +44.9% to +63.6%, chance of being better 0.0% | **Breached** |
| `quit_before_room_1` (Occurrence, lower is better) | 46 / 365 (12.6%) | 1 / 323 (0.3%) | no inference: Flagsmith needs at least 5 conversions per arm, and learn_by_doing has 1 | **Holds**: it moved strongly the good way |
| Sample ratio (365 / 323 vs 50/50) | | | `srm_p_value: null` ([upstream bug](../../docs/upstream-issue-srm.md)) | **p = 0.109**, computed locally (chi-square). Healthy |

**`room_1_time`:**
- Flagsmith's Mean averages over every exposed identity, so a player who never finished counts as 0 s (§5.3).
- Among completers only, the means are 5.97 s vs 8.07 s: **+2.10 s** (95% CI +1.77 to +2.44 s, +35%).
- Both views agree, so the breach does not depend on how the Mean is computed.

**A/A (experiment 3, the same 688 identities):**

| Arm | Exposed | Completed | Rate |
|---|---|---|---|
| control | 352 | 326 | 92.6% |
| b | 336 | 315 | 93.8% |

- **Flagsmith:** lift +1.2%, 95% CI −2.9% to +5.3% (crosses zero), chance to beat control 72.1%, so **inconclusive, as expected**.
- **SRM:** p = 0.542, computed locally.
- **What this validates:** bucketing, exposures and the warehouse pipeline, on exactly the traffic the real experiment saw.
- **Independence:** the two flags were assigned independently. The 2×2 table is 196 / 169 / 156 / 167, χ² = 2.00, p = 0.157.

## 4. Decision under the pre-registered rule

| Rule | Outcome |
|---|---|
| Primary chance to beat control > 95% | ✔ (> 99.99%) |
| No guardrail breached (wrong way with > 95% probability) | ✖ `room_1_time` is slower with ≈ 100% probability |
| SRM p ≥ 0.001 | ✔ (0.109) |

**Decision: keep control; do not ship `learn_by_doing`.**
- **How it is carried out:** Flagsmith `complete` with `rollout_decision = control`, from the Liveforge editor's **Ship winner…** dialog. The editor applies the same rule ([`U.decide`](../../addons/liveforge/runtime/lf_util.gd)) and offers "Keep control".
- **Who presses it:** the `complete` gate stays with a human.

**The trade-off we report:** with learn-by-doing, about 12 more of every 100 players finish room 1, almost all of them players who would otherwise have quit at the panel. Each finisher spends about 2 seconds longer in the room.

## 5. Secondary analyses (not pre-registered)

These are produced by [analyze.py](analyze.py).
- **The join:** after the run, the script joins each bot identity to its assigned variants with read-only SDK calls (`GET identities/?identifier=…`, the same hashing the game saw). The bots never saw these values.

### 5.1 Who the effect comes from

| Profile | Control: completed | learn_by_doing: completed | Control: completers' time | learn_by_doing: completers' time |
|---|---|---|---|---|
| novice | 84 / 130 (65%) | 103 / 104 (99%) | 6.0 s | 9.5 s |
| casual | 159 / 159 (100%) | 151 / 151 (100%) | 5.8 s | 7.6 s |
| expert | 76 / 76 (100%) | 68 / 68 (100%) | 6.3 s | 7.0 s |

- **The completion gain is entirely novices.**
  - Control lost 37 of them at the guided panel (`quit_modal`) and 9 to impatience.
  - Learn-by-doing lost 1 novice, to impatience.
- **The time cost falls on everyone, but most on novices:** +3.5 s for novices, +0.7 s for experts.

### 5.2 Sessions not in the analysis

12 of 700 sessions are not in Flagsmith's counts. That's expected.
- **No flags (2 sessions):** these never received live flags.
- **Late flags (10 sessions):**
  - These received flags after room 1's 3-second wait, so they were shown the default guided screen.
  - By design, they sent **no exposure**, because the variant they saw wasn't Flagsmith's assignment.
  - 8 were assigned learn_by_doing (6 completed, 2 quit at the guided panel they were shown instead) and 2 were assigned control.
  - Flag latency doesn't depend on the arm, and 8 vs 2 is within chance (binomial p ≈ 0.11).
- **Cross-check:** after dropping these 12, the session log reproduces Flagsmith's counts exactly: 365 / 323 exposed, 319 / 322 completed, and 352 / 336 with 326 / 315 completed for the A/A.

### 5.3 What Flagsmith's Mean means

- **How it's computed** (`api/experimentation/results_query.py`):
  - Each identity's value is `avg_if(value, event)`, which is NULL when the identity never sent the event.
  - The variant mean is `sum / n`, where `n` counts every exposed identity.
- **The effect:** for a "time to finish" metric, a non-finisher counts as 0 s, so the mean mixes completion into time.
- **Here:** it inflated the apparent lift (+54% vs +35% among completers) without changing the verdict.

## 6. What we learned

1. **A text wall costs players before they play.** In this model, one in ten players quit at the guided panel. Learn-by-doing removes that loss almost completely.
2. **The guardrail definition favoured control, and we found that only after the data.**
   - `room_1_time` starts at the first movement input.
   - Guided players read the panel *before* that input, so the clock never sees it.
   - Learn-by-doing players read the prompts *while* moving, so the clock does see it.
   - So part of the "breach" is where the reading time is counted, not a slower room.
   - We still follow the binding rule. Changing the guardrail after seeing results is exactly what pre-registration exists to prevent.
3. **A follow-up experiment should measure time from the first frame to the exit**, which counts reading in both arms, and could test a hybrid: one line of goal text, then contextual prompts. It is not run here; it would need its own pre-registration.
4. **Tooling bug found while analysing:**
   - Flagsmith's `chance_to_win` already follows each metric's direction.
   - The Liveforge editor flipped it a second time for lower-is-better metrics, so this breach would have shown as "Guardrail holds".
   - It was fixed in commit `3d6a4d5`, with regression tests, before any decision.
   - Flagsmith's numbers were never affected.
5. **Flagsmith 2.295.2 returns no SRM p-value** for experiments whose variants have 0% default weight. Liveforge and the Agent Skill compute it locally. The upstream issue draft is in [docs/upstream-issue-srm.md](../../docs/upstream-issue-srm.md).

## 7. Deviations from the pre-registration

| Deviation | Effect |
|---|---|
| The stopping rule was met within minutes of simulated traffic, not over 36 hours | None on the bot result. The hypothesis's 36-hour window only matters for human traffic |
| 12 sessions not exposed (§5.2) | Excluded by Flagsmith's exposure-based analysis, as designed |
| Analysis tooling changed after the data: the editor verdict fix and the `decide` rule in `3d6a4d5`, plus these scripts | Display and decision code only. The game, flags, metrics, allocation and bot model were unchanged from `7acc6e0` |
| Secondary analyses in §5 | Labelled as not pre-registered; they don't feed the decision |
| Game changes after the bot run: a live-event ribbon on the title screen (event name only) and its banner on the results screen. `Liveforge.variant()` now returns `""` for a disabled flag. Release builds now tag `cohort=human`, as the pre-registration specifies; before this, human sessions had no cohort trait. A runtime fix makes traits set while a request is in flight reach Flagsmith; before it, the `cohort=human` tag could have been dropped. Rooms 2–4 now follow room 1 for players in the `new_rooms` rollout, and the game has sound (both arms alike). Room 1's code is unchanged apart from sound calls and a hit counter. A human now sees a home screen and, the first time, a three-slide skippable intro story before room 1. The intro is lore only: a test checks it never mentions goals or controls, and home-screen splash lines are filtered the same way. A player who quits during it is never exposed, so the arms are unaffected. Rooms can be paused, which also pauses `room_1_time`. **Phones:**
  - The on-screen stick and DASH button replace keys, and both onboarding styles name them instead of keys. It is the same information in the same places ("Move with the stick…", "Tap DASH…"); bots and keyboard players keep the original text, and a test checks this.
  - Tapping anywhere on the guided panel starts play.
  - The DASH button is visible from the start in both arms.
  - RESTART ROOM restarts room 1's timer (room 1 events still count once per session) | No effect on any recorded session. Bots skip both screens, room 1 is unchanged, and the experiment's flag is enabled while it runs. A human cohort would play this build |

There were no changes to the hypothesis, metrics, allocation, bot profiles or decision rule.

## 8. Limitations

- **Bots, not people.** The quit-at-the-panel mechanism is part of the bot model (impatient readers, [BOT_MODEL.md](BOT_MODEL.md)). The result shows how the design interacts with that model, not human preference.
- **Human cohort.** Human players, when the web build is public, are a separate, directional cohort.
  - On the web, closing the tab never reaches the game, so `quit_before_room_1` isn't recorded for web players.
  - Room-1 completion is still measured: an exposed player who never completes counts as not converted.
- **One room, one session.** Retention is out of scope.
- **Warehouse.** It is the Flagsmith-database warehouse, documented for trying out experimentation.

## 9. Reproduce

```bash
python bots/crowd.py -n 700 -k 12 --env Development --real-experiment --out bots/out/real_sessions.csv
python -I tools/fetch_results.py --refresh          # Flagsmith results -> results.json, aa_results.json
python -I experiments/onboarding/analyze.py         # variant join + tables -> bot_sessions.csv, secondary.json
python -I experiments/onboarding/analyze.py --offline   # tables again from the committed CSV, no network
```
