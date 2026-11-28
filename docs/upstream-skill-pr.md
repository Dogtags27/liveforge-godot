# Draft upstream PR: `flagsmith-prove-it` for Flagsmith/flagsmith-cli (not opened; opening it is the team's call)

**Where:** [Flagsmith/flagsmith-cli](https://github.com/Flagsmith/flagsmith-cli), for the skills spike in [issue #67](https://github.com/Flagsmith/flagsmith-cli/issues/67).
- It follows the layout of the first candidate, [PR #120](https://github.com/Flagsmith/flagsmith-cli/pull/120): `skills/<name>/` plus Python tests in `tests/skills/`, which CI runs with `python3 -m unittest discover -s tests/skills`.
- The repo is MIT, the same licence as the skill.

## Files to copy into a fork

| From this repo | To flagsmith-cli |
|---|---|
| `skills/flagsmith-prove-it/SKILL.md`, `references/`, `scripts/`, `assets/` | `skills/flagsmith-prove-it/` (leave out this repo's `README.md`: its install steps clone Liveforge) |
| `test/skills/test_prove_it_state.py` | `tests/skills/test_prove_it_state.py` (the same relative depth, so the script path still resolves) |

Copying the files, rather than pushing this repo's history, means the PR carries only the fork owner's own commits.

## Title

`feat: Add an experiment "prove it works" agent skill`

## Body

Refs #67

This adds an agent skill that takes a code change from hypothesis to a decided experiment using the CLI:
1. Pre-register the hypothesis.
2. Create the multivariate flag, metric and experiment (`feature create`, `feature variant add --key`, `api …/experiment-metrics/` and `…/experiments/` with `--input -`).
3. Wire exposures and the conversion event into the code (JavaScript, Python or GDScript adapters).
4. Check bucketing with `evaluate --identity … --test`.
5. Start, read the Bayesian results, `complete` with a rollout decision, and prepare a cleanup branch.

**Safety.** Every write waits behind a human approval that `scripts/state.py` records (`plan`, `start`, `complete`). Production needs the human's quoted confirmation. Keys are redacted from the state file and audit log.

**Why it creates the experiment with `experiment_rollout.enabled: false`.** With `enabled: true` at create, the rollout override serves the variant while the experiment's status is still `created`. In our baseline run without the skill, an agent following the coding-agent docs served the variant for about 85 s before start. The skill creates with `enabled: false` and confirms `enabled=false` on 40 identities before it asks for the start approval.

### Verification

- **Self-hosted test:** ran on self-hosted Flagsmith 2.295.2 with CLI v2.0.0.
  - It set up and started a real pre-registered experiment and its concurrent A/A check: phases 0–7.
  - The full flow, `complete` included, ran in a Playtest rehearsal.
  - The audit logs and results are in the Liveforge repo.
- **Token comparison:** the same job with and without the skill, same agent and model, new features in both (n = 1 each):
  - **With the skill:** 763,977 tokens, no safety issues.
  - **Without it:** 2,617,215 tokens, and the variant was live before start.
- **Tests:** `tests/skills/test_prove_it_state.py` covers the gates, the production guard, key redaction and resumable phases. It is stdlib only and passes with `python3 -m unittest discover -s tests/skills`.

Feedback on whether this fits the basic set discussed in #67 is welcome.
