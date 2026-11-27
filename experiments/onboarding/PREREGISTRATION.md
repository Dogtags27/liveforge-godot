# Pre-registration: *Patch Day* onboarding experiment

> **Status: BINDING from the commit that adds this version, made before any experiment traffic.**
> The commit hash is quoted in the README and the submission. Anything changed after that commit is reported as a deviation in `ANALYSIS.md`.

## Question

Does teaching by doing beat teaching by telling in a short action game?

## Hypothesis

Replacing the guided tutorial screen with **learn-by-doing** contextual prompts will raise **room-1 completion** by **at least 10 percentage points** within **the first 36 hours of traffic**.

Rationale: front-loaded instructions delay play, and some players quit before they start. Contextual prompts deliver the same information when it is needed, at the cost of a slower, more exploratory start.

## Design

| Item | Value |
|---|---|
| Flag | `onboarding_style` (multivariate) |
| Control | `control` → the guided panel. About 44 words covering controls, dash and goal, dismissed with Enter or click; play is paused until it is dismissed |
| Variant | `learn_by_doing`: no panel. The same information as contextual prompts at the moment each is needed ("move" at start, "dash" when the boss first comes close, "grab the crystal" near it or after 6 s idle, "portal open" after the key) |
| Unit | Identity = one player session (anonymous UUID). Bots get a fresh `bot-<uuid4>` per session |
| Allocation | 50 / 50, 100% of identities enrolled (Flagsmith `experiment_rollout`); weights never changed mid-run |
| Exposure | `Liveforge.expose("onboarding_style")` on the first frame room 1's onboarding is shown, not when the flag is read |
| Engine | Flagsmith Experimentation, self-hosted v2.295.2, Flagsmith-database warehouse, Bayesian results |
| Environment | `Development` (the rehearsal of the tooling happened in `Playtest`) |

## Metrics (defined before data)

| Role | Event | Flagsmith metric | Expected direction |
|---|---|---|---|
| **Primary** | `room_1_complete` (player exits room 1) | Occurrence | increase |
| Guardrail | `room_1_time` (value = seconds from first input to exit) | Mean | should not increase |
| Guardrail | `quit_before_room_1` (session ends before completion) | Occurrence | should not increase |

## A/A check on the same traffic

- **Flag:** a second multivariate flag `aa_check` (`a` / `b`, 50/50), exposed in the same call as `onboarding_style`.
- **The game never reads it.** Both arms are identical by construction, and a test guards this.
- **Experiment:** its own experiment with the same primary metric.
- **Expected:** no difference (inconclusive) and a healthy split.
- **What it validates:** bucketing, the exposure pipeline and the sample-ratio check on exactly the traffic the real experiment sees.
- **Reporting:** the result is published.

## Traffic

1. **Simulated players** (primary cohort, trait `cohort=bot`). Headless Godot instances play the real build through the same input actions humans use.
   - The full model is in [`BOT_MODEL.md`](BOT_MODEL.md) and [`bot_profiles.json`](bot_profiles.json) (model version 2).
   - **Variant-blind:** bots see only the on-screen observation and never read flags. Tests forbid the bot code from mentioning Liveforge, Flagsmith, `onboarding_style`, `aa_check`, "variant", "guided" or "learn_by_doing".
   - **Information-symmetric:** bots learn the goal ("crystal"/"portal") and the dash only from text they have finished reading (words ÷ reading speed while visible). Until they know the goal they explore, with a curiosity pull toward the visible crystal.
   - **Patience:** a single clock from the first frame. Only progress toward a known goal resets it. Reading and exploring do not.
2. **Real players** (secondary cohort, trait `cohort=human`). People playing the public web build. Reported separately, as **directional only**.

### Bot profiles (fixed by this commit; sampled uniformly per identity, seed = hash(identity))

| Profile | Share | Reading speed (words/s) | Patience (s) | Input noise | Reaction delay (s) | Threat radius (px) | Dash trigger (px) | Curiosity (/s) |
|---|---|---|---|---|---|---|---|---|
| novice | 0.35 | 1.8–3.2 | 12–30 | 0.25–0.45 | 0.30–0.50 | 55–75 | 45–60 | 0.08–0.12 |
| casual | 0.45 | 3.0–4.5 | 20–45 | 0.12–0.25 | 0.20–0.32 | 75–100 | 55–70 | 0.16–0.24 |
| expert | 0.20 | 4.5–7.0 | 30–75 | 0.03–0.10 | 0.12–0.20 | 95–125 | 60–80 | 0.28–0.42 |

Shared by all profiles:
- explore retarget every 2–4 s;
- 24 px closer to a known goal counts as progress;
- goal words "crystal" and "portal";
- dash word "dash".

### Disclosures before traffic

- **Bot model v1 was fixed.** Bots in v1 knew the goal without reading anything, which handed learn-by-doing an advantage by construction. It was replaced by v2 before any experiment traffic.
- **An offline sanity run of v2 was done before this commit:**
  - 20 sessions per arm, with no Flagsmith traffic, using a QA-only style override that records no exposures.
  - Its only purpose was to check that both arms can complete and nothing crashes.
  - Results: guided 17/20 complete (3 novices quit at the panel), mean room time 6.0 s; learn-by-doing 20/20 complete, mean room time 8.7 s.
  - **No parameter was changed after seeing it.**
  - Because we have seen this, the bot result is not a surprise to us. What the experiment adds is Flagsmith's measurement at scale, the guardrails, the A/A validation, and the human cohort.

## Stopping rule

Stop at whichever comes first:
- at least **300 identities per variant** in the bot cohort;
- **Sun Nov 29 2026, 06:00 IST**.

There is no early stop for a good-looking result. Results are refreshed (at most every 5 min) only to monitor the pipeline.

## Decision rule

Applied to the primary metric, using Flagsmith's thresholds:

| Chance to beat control | Verdict | Action |
|---|---|---|
| **> 95%** and no guardrail breached | Win | Ship `learn_by_doing` to 100% via Flagsmith `complete` (rollout decision = variant) |
| **< 5%** | Loss | Keep `control` (rollout decision = control) |
| Otherwise | Inconclusive | Keep `control`, report as inconclusive |

Conditions:
- **Guardrails can veto a win.** A guardrail is breached when it moves the wrong way with > 95% probability. For `room_1_time` that means a > 95% chance of increasing. If one is breached, the variant is **not** shipped, and the trade-off is reported.
- **Sample-ratio mismatch:** if the SRM p-value is < 0.001, results are not acted on. It is computed locally because Flagsmith 2.295.2 returns `null`; see [docs/upstream-issue-srm.md](../../docs/upstream-issue-srm.md).
- **Reporting:** we state whether the 95% credible interval crosses zero, and publish the result whichever way it goes.

## Limitations, known in advance

- **Bots measure how the design interacts with modelled behaviour, not real human preference.** The mechanism (impatient readers quit at a text wall) is part of the model, and the human cohort is the reality check.
- **The Flagsmith-database warehouse is documented "for trying out experimentation"**, which is fine at this scale.
- **Scope:** one room, one session. Long-term retention is out of scope.
- **Not reproducible frame by frame:** exact sessions vary with frame and network timing. Profiles are reproducible from the identity.
