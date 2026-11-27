# Pre-registration — *Patch Day* onboarding experiment

> **Status: DRAFT.** This becomes binding when it is committed with the bot profiles filled in, **before any experiment traffic**. The commit hash is quoted in the README and the submission. Anything changed after that commit is reported as a deviation in `ANALYSIS.md`.

## Question

Does teaching by doing beat teaching by telling in a short action game?

## Hypothesis

Replacing the guided tutorial screen with **learn-by-doing** contextual prompts will raise **room-1 completion** by **at least 10 percentage points** within **the first 36 hours of traffic**.

Rationale: front-loaded instructions delay play, and some players quit before they start.

## Design

| Item | Value |
|---|---|
| Flag | `onboarding_style` (multivariate) |
| Control | `guided`: a tutorial screen with the controls and goal, dismissed with a button |
| Variant | `learn_by_doing`: no screen; the same information shown as short contextual prompts at the moment each control is first needed |
| Unit | Identity = one player session (anonymous UUID). Bots get a fresh identity per session |
| Allocation | 50 / 50, 100% of identities enrolled, weights never changed mid-run (Flagsmith quarantines identities seen in more than one variant) |
| Exposure | Recorded **where the onboarding is shown** (`Liveforge.expose("onboarding_style")` on the first frame of room 1), not when the flag is read |
| Engine | Flagsmith Experimentation (self-hosted, Flagsmith-database warehouse), Bayesian results |

## Metrics (defined before data)

| Role | Event | Flagsmith metric | Expected direction |
|---|---|---|---|
| **Primary** | `room_1_complete` (fires when the player exits room 1 alive) | Occurrence | increase |
| Guardrail | `room_1_time` (value = seconds from first input to exit) | Mean | should not increase |
| Guardrail | `quit_before_room_1` (session ends before `room_1_complete`) | Occurrence | should not increase |

## Traffic

1. **Simulated players (primary cohort, trait `cohort=bot`).** Headless Godot instances play the real build. Bots are **variant-blind**: they never read the flag and react only to what is on screen (text visible, enemy positions, prompts). Behaviour profiles are listed below and fixed in this commit.
2. **Real players (secondary cohort, trait `cohort=human`).** People playing the public web build. Reported separately as **directional only**.
3. **A/A run first.** Both arms identical, to validate bucketing and the sample-ratio check before the real run. Its results are published.

### Bot profiles (fill in before committing — fixed thereafter)

| Profile | Share | Reading speed | Patience before quitting | Input noise | Skill |
|---|---|---|---|---|---|
| novice | ⟨…⟩ | ⟨words/s⟩ | ⟨s⟩ | ⟨…⟩ | ⟨…⟩ |
| casual | ⟨…⟩ | ⟨…⟩ | ⟨…⟩ | ⟨…⟩ | ⟨…⟩ |
| expert | ⟨…⟩ | ⟨…⟩ | ⟨…⟩ | ⟨…⟩ | ⟨…⟩ |

Profiles are sampled per identity from a seeded RNG (seed = hash of the identity), so a session is reproducible from its id.

## Stopping rule

Stop at whichever comes first:
- at least **300 identities per variant** in the bot cohort;
- **Sun Nov 29 2026, 06:00 IST**.

No early stop for a good-looking result.

## Decision rule

Applied to the primary metric only, using Flagsmith's thresholds:

| Chance to beat control | Verdict | Action |
|---|---|---|
| **> 95%** | Win | Ship `learn_by_doing` to 100% via Flagsmith `complete` (rollout decision = variant) |
| **< 5%** | Loss | Keep `guided` (rollout decision = control) |
| Otherwise | Inconclusive | Keep `guided`, report as inconclusive |

Reporting conditions:
- **Guardrails can veto a win:** if a guardrail moves the wrong way with > 95% probability, the variant is not shipped.
- **Sample-ratio mismatch:** if Flagsmith flags an SRM, results are not acted on.
- **What gets reported:** we say whether the 95% credible interval crosses zero, and the result is published **whichever way it goes**.

## Limitations, known in advance

- **Bots measure how the design interacts with modelled behaviour, not real human preference.** That is why the human cohort is reported separately.
- **The Flagsmith-database warehouse is documented "for trying out experimentation"**, which is fine for this scale.
- **One room, one session.** Long-term retention is out of scope.
