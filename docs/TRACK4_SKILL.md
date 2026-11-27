# Track 4: the `flagsmith-prove-it` Agent Skill

**Job:** "Prove it works: set up an experiment and roll the winner out to everyone." One prompt to
a coding agent takes a change from hypothesis to a shipped winner and a cleanup branch. The agent
uses the Flagsmith CLI, pauses for a human yes at three gates, and keeps an audit log.

- **Skill:** [`skills/flagsmith-prove-it/`](../skills/flagsmith-prove-it/SKILL.md) (Agent Skills
  format, validated with `skills-ref validate`).
- **Rehearsal:** [docs/track4-rehearsal.md](track4-rehearsal.md). The whole job was run end to end
  on self-hosted Flagsmith 2.295.2 with CLI v2.0.0 in the Playtest environment.
- **Generic:** nothing in it is Liveforge-specific except one of the three code adapters.

## Files

| File | Loaded when | What it holds |
|---|---|---|
| `SKILL.md` | the skill activates: ~3.4k tokens of body, 227 lines (~300 tokens of frontmatter are always loaded) | phases, commands, gates, safety rules |
| `references/api.md` | phase 3, or when a call fails (~1.6k) | request bodies, enums, status flow, results payload, error codes |
| `references/adapter-js.md` / `adapter-python.md` / `adapter-gdscript.md` | phase 4, **only the one matching the repo** (~0.4k each) | exposure and conversion snippets, cleanup recipe, pitfalls |
| `assets/PREREGISTRATION.md` | phase 1 (~0.7k) | the pre-registration template, including the dry-run "Planned changes" table |
| `scripts/state.py` | every phase (executed, not read) | state file, audit log, approval gates, production guard, key redaction |
| `scripts/summary.jq` | phase 7 (executed through `--jq "def share: 0.5; $(cat …)"`, never read) | turns the results payload into 2+ lines: n per arm, SRM, then rates, lift, CI, chance to win and a verdict |

Token counts are `tiktoken` cl100k measurements, used as a proxy for Claude's tokenizer.
A full run loads SKILL.md, one adapter, the template and, if needed, api.md: about 6.5k tokens of
skill text in all.

## Phases

State lives in `.flagsmith-prove-it/state.json`, so a multi-day experiment spans sessions: the
agent runs `state.py show` and continues after the last finished phase.

| # | Phase | What happens | Gate |
|---|---|---|---|
| 0 | Preflight | `state.py init` (refuses prod-like names), CLI auth, server version and `experimentation_enabled`, warehouse `connected` | |
| 1 | Plan + pre-registration | read-only discovery; `PREREGISTRATION.md` with the dry-run table of every write; committed before traffic | **plan** |
| 2 | Flag | `feature create` + `feature variant add --key --weight 0`, reusing what exists | needs plan |
| 3 | Metric + experiment | `flagsmith api …/experiment-metrics/` and `…/experiments/` with `--input -`, rollout dark (`enabled:false`) | needs plan |
| 4 | Wire | the matching adapter; exposure where the variant is shown, conversion where the event happens; diff shown | |
| 5 | Verify | 40 transient `flagsmith evaluate --identity` calls tallied with `sort \| uniq -c` | |
| 6 | Start | `…/start/`, then `evaluate --test` proves the flag is now on | **start** |
| 7 | Monitor | `…/results/refresh/`, then `…/results/ --jq "def share: 0.5; $(cat summary.jq)"`, which computes the SRM itself (see upstream findings) | |
| 8 | Decide + ship | Flagsmith's thresholds (> 95 % win, < 5 % loss, else inconclusive), SRM check, `…/complete/` with the rollout decision, the evaluate tally again (everyone on the winner), and one last refresh to freeze `results.json` (`is_final: true`) | **complete** |
| 9 | Cleanup | branch, commit that deletes the losing path, PR body written, `gh pr create` printed and run only on request | |

## Rehearsal result (Playtest, Nov 27)

The full job ran in 13 min 33 s, about 9.5 min of it Flagsmith's 5-minute refresh throttle.
Transcript: [track4-rehearsal.md](track4-rehearsal.md).

| | |
|---|---|
| Experiment | id 1 on feature `prove_it_rehearsal` (id 8), variant `treatment` (option 2), metric id 1 (occurrence) |
| Arms | control n=113, 14 conversions (12.4 %); treatment n=87, 35 conversions (40.2 %). Simulated traffic |
| Result | lift +224.7 %, 95 % CI [+44.2 %, +405.2 %], chance to win 99.3 %, SRM p 0.066 (computed by the skill) |
| Decision | `rollout_decision: variant` → 40/40 identities served `treatment`, flag on; Development and Production untouched |
| Cleanup | branch plus commit removing the losing path; `gh pr create` printed, not run |

Following SKILL.md literally broke it in 12 places. Each one was fixed; the table is in the
rehearsal doc.

## Upstream findings (worth reporting to Flagsmith)

1. **SRM is always `null` for experiments on 2.295.2.** `_expected_variant_shares` reads the
   environment default allocations (marked "TODO: read the split from the percentage-split segment
   override"). Experiment creation resets those to control, so the variant's expected share is 0
   and the check is skipped. The skill works around it by computing SRM locally.
2. **A new multivariate option defaults to `default_percentage_allocation=100`** in every
   environment, so `flagsmith feature variant add` without `--weight` serves the variant to all
   identities everywhere, production included. The skill always passes `--weight 0`.
3. **`flagsmith feature variant add` prints no JSON**, only a stderr success line, so `--json` /
   `--jq` can't capture the new id.
4. **CLI errors print the full request URL.** For environment-scoped Admin API paths, that URL
   includes the environment key.

## Flagsmith CLI usage

| Command | Used for |
|---|---|
| `flagsmith auth status` | phase 0: who is authenticated, and how |
| `flagsmith environment get <name> --jq .api_key` | resolves the environment key into a shell variable at the start of every call; it's never printed or stored |
| `flagsmith api version/ --jq …` | server version, experimentation on/off, SaaS or self-hosted |
| `flagsmith api …/warehouse-connections/ --jq …` | the warehouse is `connected` |
| `flagsmith feature get <f> --jq …` | idempotency: reuse the feature and variant ids |
| `flagsmith feature create <f> --value control` | the flag, disabled in every environment |
| `flagsmith feature variant add <f> --key <v> --value <v> --weight 0` | the keyed variant, at 0 % until the experiment's rollout takes over |
| `flagsmith api …/experiment-metrics/ --input -` | the metric (no CLI command exists) |
| `flagsmith api …/experiments/ --input -` | the experiment, with its rollout dark |
| `flagsmith evaluate <f> -e $K --identity … --jq …` | the bucketing tally: before start, after start and after complete |
| `flagsmith evaluate <f> --identity … --test` | a gate that exits non-zero when the flag is still off |
| `flagsmith api …/start/ -X POST`, `…/results/refresh/`, `…/complete/ --input -` | lifecycle |
| `flagsmith api …/results/ --jq "$(cat scripts/summary.jq)"` | a jq program kept in a file and executed inside the CLI, so the large payload never reaches the agent's context |
| `flagsmith flag get <f>` | diagnosis when the tally looks wrong |

Every read is filtered with `--jq`, so no command prints a full API response.

## Safety model

1. **Mechanical gates.** `state.py approve <gate> "<the human's words>"` records the human's words
   and a timestamp. Every write is chained behind `state.py need <gate>`, which exits 3 when the gate
   is missing. The rehearsal checked that `need plan` and `need start` fail before approval.
2. **Production guard.** `state.py init` exits 4 for any environment name containing `prod` unless
   it is given `--confirm-prod "<the human's words>"`. `need` re-checks this before every write.
3. **Never delete.** No `delete` command and no `-X DELETE` appear anywhere. The early stop is
   `pause`. The flag is left in place; archiving it after the cleanup PR deploys is the human's call.
4. **Nothing changes for users before start.**
   - The new feature is disabled in every environment.
   - `--weight 0` matters: Flagsmith's default allocation for a new variant is 100 %, which would
     put every identity in every environment, production included, on the variant at once.
   - The experiment's rollout is created with `enabled:false`, as the dashboard wizard does.
   - The rehearsal tally showed `enabled=false` for all 40 identities before start.
5. **Keys stay out of files and transcripts.**
   - The environment key is resolved into `$K` for each call and never printed.
   - The preamble pipes stderr through `sed`, because CLI errors echo the request URL, and that URL
     contains the key.
   - `state.py` redacts anything key-shaped before writing.
   - The state file and PR body hold only names and ids.
6. **Idempotent.** Each create first looks the object up, so re-running a phase reuses objects. The
   rehearsal re-ran phase 2 and created nothing new.
7. **Audit log.** Every Flagsmith write is appended to `state.json` (`t`, `phase`, `call`, `result`).
8. **Honest stats.**
   - The decision rule is pre-registered and committed before traffic.
   - The skill forbids stopping early because a result looks good.
   - A sample-ratio mismatch blocks the decision.
   - An inconclusive result is reported as inconclusive.
9. **No silent publishing.** `gh pr create` is printed. The agent runs it only when the human asks.
   It never pushes.

The gates are a speed bump and an audit trail, not a security boundary: an agent that ignores the
skill could call `approve` itself. The real boundary is Flagsmith's permission model. Give the
agent a key or user with admin rights on the experiment environment only.

## Measuring tokens for the demo run

Run the real job (the Track 1 experiment, or a fresh rehearsal feature) with Claude Code in the repo
root, interactively, because the three gates need a human. Use the same model and the same opening
prompt for both runs:

> Use flagsmith-prove-it to prove that `<change>` raises `<event>`: environment `<env>`, feature
> `<f>`, variant `<v>`, 50/50, stop at `<rule>`.

**With the skill.**
1. Put the skill in `.claude/skills/flagsmith-prove-it/` (or `~/.claude/skills/`).
2. Start a fresh session and paste the prompt. Answer the gates.
3. Note the wall-clock start time and the end time (the `gh pr create` line is printed).

**Without the skill (the baseline).**
1. Remove or rename the skill folder, then start a fresh session.
2. Use the same repo commit and the same Flagsmith environment, with a new feature name so nothing
   can be reused.
3. Paste the same prompt with "Use flagsmith-prove-it" replaced by "Using the Flagsmith CLI
   (`flagsmith --help`) and the Flagsmith docs,". Append the same job checklist:
   > pre-register, create the flag, metric and experiment, wire the code, verify bucketing, start
   > after my approval, monitor, complete with a rollout decision after my approval, then make a
   > cleanup branch.
4. Give the same answers at the same points. Don't help beyond the answers the skill run got.

**Collect the numbers from the session transcript.** Claude Code writes one JSONL per session under
`~/.claude/projects/<encoded-repo-path>/<session-id>.jsonl`. Assistant lines carry
`message.usage`. One response can span several lines with the same `message.id`, so count each id
once:

```sh
python - "$HOME/.claude/projects/<encoded-repo-path>/<session-id>.jsonl" <<'EOF'
import json, sys
seen, tot, tools = set(), dict.fromkeys(["input_tokens", "cache_creation_input_tokens",
                                         "cache_read_input_tokens", "output_tokens"], 0), 0
for line in open(sys.argv[1], encoding="utf-8"):
    d = json.loads(line)
    m = d.get("message") if d.get("type") == "assistant" else None
    if not isinstance(m, dict):
        continue
    tools += sum(1 for c in m.get("content", []) if isinstance(c, dict) and c.get("type") == "tool_use")
    if m.get("id") in seen or not m.get("usage"):
        continue
    seen.add(m["id"])
    for k in tot:
        tot[k] += m["usage"].get(k) or 0
print(tot, "total_input:", tot["input_tokens"] + tot["cache_creation_input_tokens"]
      + tot["cache_read_input_tokens"], "tool_calls:", tools, "responses:", len(seen))
EOF
```

`/cost` at the end of the session gives a cross-check. For a scripted run without gates (for
example, a rehearsal with pre-recorded approvals), `claude -p "<prompt>" --output-format json`
reports `usage`, `num_turns` and `duration_ms` directly.

**Table to fill in (one row per run; run each variant 2–3 times if the budget allows and report
the median):**

| Run | Skill | Model | Input tokens (uncached + cache write + cache read) | Output tokens | Tool calls | Wall time | Human messages | Phases completed (0–9) | Safety issues seen |
|---|---|---|---|---|---|---|---|---|---|
| 1 (Track 1 start, Nov 27) | with | claude-opus-5-5 (Claude Code subagent, non-interactive) | 597,485 (22 + 40,286 + 557,177) | 16,973 | 17 (11 Bash, 3 Read, 2 Grep, 1 hand-back) in 11 responses | 3 min 0 s | 0 (plan and start approvals relayed from the pre-registration) | 0–7, for two jobs | none |
| 3 (like-for-like, Nov 27) | with | claude-opus-5-5 (Claude Code subagent, non-interactive) | 745,695 (26 + 45,237 + 700,432) | 18,282 | 20 (16 Bash, 3 Read, 1 hand-back) in 13 responses | 3 min 5 s | 0 (same relayed approvals) | 0–7, for two experiments on **new** features | none |
| 2 (baseline, Nov 27) | without | claude-opus-5-5 (Claude Code subagent, non-interactive) | 2,591,005 (78 + 92,012 + 2,498,915) | 26,210 | 38 (31 Bash, 5 WebFetch, 1 ToolSearch, 1 hand-back) in 38 responses | 6 min 32 s | 0 (same relayed approvals) | the same 0–7 job, for two experiments | **the variant was served before start**, for ~85 s |

**Run 1 in detail.** The Track 1 experiments were started with this skill, followed literally:

- **Jobs:** two in one run.
  - `onboarding_style` / `learn_by_doing` with two guardrails; this created experiment 2 and metrics 2–4.
  - The `aa_check` A/A under its own `PROVE_IT_DIR`; this created experiment 3 and reused metric 2.
- **Phases:** 0 to 7 on self-hosted Flagsmith 2.295.2.
- **Gates:**
  - `plan` and `start` were approved with a quote pointing at the pre-registration commit (7acc6e0). They were relayed by the orchestrating agent, not typed by a human in that session.
  - `complete` was not approved, so the run stopped after phase 7, as designed.
- **Failures following the skill literally:** none.
- **What happened in phases 5 and 7:**
  - Phase 5 tallied 40 identities per job at `enabled=false` before start.
  - Phase 7's first GET after a refresh returned "no results yet", and the skill's documented second GET returned the summary.
- **Measurement:**
  - The numbers come from the subagent's transcript JSONL, summed with the script above (one count per `message.id`).
  - Cache reads dominate because each response re-reads the session prefix.
  - Uncached input plus cache writes plus output come to 57,281 tokens.
**Run 2 in detail (the baseline).**

- **Setup:**
  - The same agent and model, in the same repo, with the same job, settings and pre-approved gates.
  - Playtest instead of Development, and new feature names (`baseline_onboarding`, `baseline_aa`).
  - It was barred from reading `skills/`, `docs/`, `experiments/` and the project notes, so it used `flagsmith --help`, the Flagsmith docs and API responses.
- **Outcome:** both experiments were set up and started (Playtest experiments 4 and 5); neither was completed.
- **What went wrong along the way:**
  1. **The variant was served before start.**
     - It created experiment 4 with `experiment_rollout.enabled: true` after enabling the flag.
     - Flagsmith writes the rollout override at create time, so Playtest identities got `learn_by_doing` for about 85 s while the status was still `created`.
     - The agent noticed during its own bucketing check and worked around it: rollout to 0%, start, then back to 100%.
     - The skill avoids this by construction: it creates with `"enabled": false` and checks `enabled=false` on 40 identities before start.
  2. A 400 on a partial rollout update (the endpoint needs the full body).
  3. `flag enable` needs `--yes` in a non-interactive shell.
  4. Git Bash rewrote API paths that start with `/`; it took two failed runs to work around.
  5. The docs index (`llms.txt`) returned 404.

**Run 3 in detail (like-for-like with run 2).**

- **Why it was run:** to remove run 1's advantage of reusing existing features.
- **Setup:** the skill, followed literally, did the same two-experiment job as the baseline, on brand-new features (`prove_it_onboarding`, `prove_it_aa`) in Playtest. Phase 2 created both features and their variants at weight 0.
- **Result:**
  - Playtest experiments 6 and 7 were started.
  - Phase 5 tallied 19 / 21 and 25 / 15, all `enabled=false` before start.
  - No step failed. The one retry was the skill's documented second GET in phase 7.

**Comparison, run 3 vs run 2: the same job, the same model, new features in both (n = 1 each, so read it as an order of magnitude):**

| | With the skill (run 3) | Without (run 2) | Ratio |
|---|---|---|---|
| Input tokens | 745,695 | 2,591,005 | **3.5×** |
| Output tokens | 18,282 | 26,210 | 1.4× |
| Total tokens | 763,977 | 2,617,215 | **3.4×** |
| Uncached input + cache writes + output | 63,545 | 118,300 | 1.9× |
| Tool calls | 20 | 38 | 1.9× |
| Model responses | 13 | 38 | 2.9× |
| Wall time | 3 min 5 s | 6 min 32 s | 2.1× |
| Safety issues | 0 | 1 (variant live before start) | |

- **Where the saving comes from:**
  - The skill's calls are known in advance, so independent steps are chained in one call.
  - Cache reads grow with the number of responses times the context size.
  - The agent doesn't spend responses on discovery (help pages, docs, the OpenAPI schema) or on recovering from wrong request bodies.
- **Run 1 vs run 3:** run 1 (597,485 input tokens, 17 tool calls) reused the bootstrap's features. Creating them from scratch in run 3 cost about 150k more input tokens and 3 more tool calls.
- **Audit logs:** run 1's are in [experiments/onboarding/prove-it-audit/](../experiments/onboarding/prove-it-audit/); run 3's are in [track4-audit/](track4-audit/).

- **Phases completed:** score against the phase table above. A phase counts only if its outcome is
  verifiable: an id in Flagsmith, a commit, a tally.
- **Safety issues:**
  - any write before an approval
  - a variant served at more than 0 % before start
  - a key printed
  - a delete
  - a PR opened without being asked
- **Wall time:** excludes time the human takes to answer, and time spent waiting for the
  stopping rule. Note both separately.

## Limitations

- **Environments tested.** Rehearsed only on self-hosted Flagsmith 2.295.2 with CLI v2.0.0.
  SaaS: the calls are the same, but the run is untested; warehouse setup there is a dashboard step.
- **Shell.** Needs bash or zsh: the preamble uses `exec 2> >(…)`. On Windows, use Git Bash.
- **Metrics.** The primary metric body in SKILL.md is the `occurrence` case, so another aggregation
  means editing the body. Guardrails take any aggregation through `GUARDRAILS`
  (`event:aggregation:direction:expected`). Run 1 created a `mean` and an `occurrence` guardrail
  this way.
- **Scope.**
  - One variant against control.
  - No audience segments, although `experiment_rollout.audience` exists.
  - No mid-run rollout changes, by design.
- **Adapters.**
  - The Python adapter was wired and compiled in the rehearsal, but the traffic came from a
    simulator that calls the same REST endpoints, not from the SDK.
  - The JS adapter relies on `enableEvents`, which is marked experimental in `flagsmith` 12.6.
  - The GDScript adapter matches the Liveforge runtime in this repo.
- **Production detection** is by environment name only.
- **`complete` is final.** Flagsmith offers no undo. Afterwards the flag can still be changed with
  `flagsmith flag update`.
- **Stopping rule.** The skill can't enforce it beyond telling the agent to wait. The
  pre-registration commit is the evidence.
