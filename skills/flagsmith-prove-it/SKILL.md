---
name: flagsmith-prove-it
description: Proves a code change works with a Flagsmith A/B experiment and rolls the winner out to everyone. Pre-registers the hypothesis, creates a multivariate flag, metric and experiment with the Flagsmith CLI, wires exposure and conversion events into the code (JavaScript, Python or Godot/GDScript adapters), verifies bucketing, starts the experiment, summarises the Bayesian results (lift, credible interval, chance to win, SRM), completes it with a rollout decision and prepares a cleanup branch that deletes the losing code path. Resumable across sessions, with human approval before every change and a guard for production environments. Use when the user wants to A/B test or experiment on a change, prove a feature helps, measure a variant against control, ship or roll out an experiment winner, or finish and clean up a Flagsmith experiment.
license: MIT
compatibility: Flagsmith 2.295 or newer (self-hosted or SaaS) with Experimentation and a connected warehouse; Flagsmith CLI v2 or newer on PATH as flagsmith; git; Python 3.8 or newer for scripts/state.py; gh only if the human asks for the PR.
allowed-tools: Read Grep Glob Bash(flagsmith evaluate:*) Bash(flagsmith feature get:*) Bash(flagsmith flag get:*) Bash(git diff:*) Bash(git status:*)
metadata:
  version: "1.0"
---

# Prove it works: experiment, winner, cleanup

Ten resumable phases (0–9). Never skip a gate. Every read uses `--jq`; never print a full API response.

## Safety rules

- **Gates** `plan` (phase 1), `start` (6), `complete` (8): only after the human says yes in this
  chat, run `python "$S/scripts/state.py" approve <gate> "<their words>"`. Every write sits behind
  `state.py need <gate>`, which fails unless approved.
- **Production**: an environment whose name contains `prod` (any case) is refused. Proceed only if
  the human explicitly confirms in chat, passing their words to `init --confirm-prod "…"`.
- **Never delete** in Flagsmith: no `delete` commands, no `-X DELETE`. To stop an experiment early
  use `pause`. `complete` is final.
- **Never print or write keys**: the environment key lives in `$K` only (state.py redacts
  key-shaped text). Every create reuses an existing object; every write is logged with
  `state.py log <phase> <result> "<command with $K, not its value>" [k=v …]`.
- Never re-weight a running experiment: identities that see two variants are quarantined.

## Every shell call starts with the preamble

bash or zsh (Git Bash on Windows). `S` = this skill's folder, quoted. Variables don't survive
between tool calls; the state file does.

```sh
S="/path/to/flagsmith-prove-it"; eval "$(python "$S/scripts/state.py" env)"
K=$(flagsmith environment get "$ENV" --jq .api_key); A="api/v1/environments/$K"
exec 2> >(sed "s/$K/<key>/g" >&2)   # CLI errors echo the URL; this keeps the key out of the transcript
```

Never add `2>&1` to a command: it bypasses that redaction.

Auth is the human's: `flagsmith login`, or an Admin API key in `FLAGSMITH_API_KEY` (SaaS) /
`FLAGSMITH_API_KEY_<host>_<port>` (self-hosted; `.` `:` → `_`, `-` → `--`).

## Phase 0: preflight

Resuming? `python "$S/scripts/state.py" show`, then continue after `phase`. Otherwise ask once, in
one message: environment, project, hypothesis (change, metric, magnitude, timeframe), feature `F`
(snake_case), variant key `V` (not `control`), conversion event, aggregation
(`occurrence|count|sum|mean`), direction (`up|down`), split (50/50), rollout (100 %), stopping rule,
optional guardrails (`event:aggregation:direction:expected_direction`, comma-separated, e.g.
`time:mean:down:not_increase`; they can't be added after phase 3).

```sh
S="/path/to/flagsmith-prove-it"
python "$S/scripts/state.py" init <ENV> <F> <V> <EVENT> &&
python "$S/scripts/state.py" set project=<id or name> api_url=<self-hosted base URL without /api/v1; omit on SaaS> [guardrails=<list>]
# preamble, then:
flagsmith auth status | head -3
flagsmith api version/ --jq '"\(.image_tag) experimentation=\(.experimentation_enabled) saas=\(.is_saas)"'
flagsmith api "$A/warehouse-connections/" --jq 'map(.status) | join(",")'
```

Stop with a one-line fix if: unauthenticated (`flagsmith login`); self-hosted < 2.295 (upgrade;
`complete` needs it); `experimentation=false` (`EXPERIMENTATION_ENABLED=true` on API and task
processor); warehouse not `connected` (self-hosted: the gated POST in
[references/api.md](references/api.md); SaaS: Environment settings › Warehouse). Then
`state.py set phase=0`.

## Phase 1: dry-run plan and pre-registration (gate `plan`)

Read what already exists (all read-only):

```sh
# preamble, then:
flagsmith feature get "$F" --jq '{id,type,variants:[(.variants // [])[]|{id,key,weight}]}' 2>/dev/null || echo new
flagsmith api "$A/experiments/?q=$F" --jq '[.results[]|{id,name,status}]'
flagsmith api "$A/experiment-metrics/" --jq '[.results[]|{id,name}]'
```

Fill [assets/PREREGISTRATION.md](assets/PREREGISTRATION.md) into `experiments/$F/PREREGISTRATION.md`.
Its *Planned changes* table is the dry run (mark each row create or reuse). Show it and ask. On
yes: `approve plan "…"`, `git add` only that file and `git commit -m "Pre-register $F experiment"`
so its hash predates traffic, then `state.py set prereg_commit=$(git rev-parse --short HEAD) phase=1`.

## Phase 2: multivariate flag and keyed variant (CLI)

```sh
# preamble, then:
python "$S/scripts/state.py" need plan || exit
FID=$(flagsmith feature get "$F" --jq .id 2>/dev/null) || {
  FID=$(flagsmith feature create "$F" --value control --description "prove-it experiment" --jq .id) &&
  python "$S/scripts/state.py" log 2 "created id=$FID" "flagsmith feature create $F --value control"; }
opt() { flagsmith feature get "$F" --jq "(.variants // [])[]|select(.key==\"$V\")|.id"; }
OPT=$(opt)
[ -n "$OPT" ] || { flagsmith feature variant add "$F" --key "$V" --value "$V" --weight 0 && OPT=$(opt) &&
  python "$S/scripts/state.py" log 2 "created id=$OPT" "flagsmith feature variant add $F --key $V --weight 0"; }
[ -n "$OPT" ] && python "$S/scripts/state.py" set feature_id=$FID option_id=$OPT phase=2
```

`--weight 0` is mandatory: the server default (100 %) would serve the variant to every identity
in every environment, production included. If `F` already exists as something else, stop and ask.

## Phase 3: metric and experiment (`flagsmith api`)

Bodies and enums: [references/api.md](references/api.md). Fill `NAME`, `HYPOTHESIS`, aggregation,
direction, `expected_direction` and `percentage_allocation` from the pre-registration (escape `"`
and `$` in text: the heredoc is JSON with shell expansion).

```sh
# preamble, then:
python "$S/scripts/state.py" need plan || exit
[ -n "$MID" ] || MID=$(flagsmith api "$A/experiment-metrics/" --jq "[.results[]|select(.name==\"$EVENT\")][0].id // empty")
[ -n "$MID" ] || { MID=$(flagsmith api "$A/experiment-metrics/" --input - --jq .id <<EOF
{"name":"$EVENT","aggregation":"occurrence","direction":"up","definition":{"version":1,"event":"$EVENT"}}
EOF
) && python "$S/scripts/state.py" log 3 "created id=$MID" "POST \$A/experiment-metrics/ $EVENT"; }
M="{\"metric\":$MID,\"expected_direction\":\"increase\"}"
for G in ${GUARDRAILS//,/ }; do IFS=: read -r GE GA GD GX <<<"$G"
  GID=$(flagsmith api "$A/experiment-metrics/" --jq "[.results[]|select(.name==\"$GE\")][0].id // empty")
  [ -n "$GID" ] || { GID=$(flagsmith api "$A/experiment-metrics/" --input - --jq .id <<<"{\"name\":\"$GE\",\"aggregation\":\"$GA\",\"direction\":\"$GD\",\"definition\":{\"version\":1,\"event\":\"$GE\"}}") &&
    python "$S/scripts/state.py" log 3 "guardrail id=$GID" "POST \$A/experiment-metrics/ $GE"; }
  M="$M,{\"metric\":$GID,\"expected_direction\":\"$GX\"}"; done
[ -n "$XID" ] || XID=$(flagsmith api "$A/experiments/?q=$F" --jq "[.results[]|select(.feature.id==$FID and .status!=\"completed\")][0].id // empty")
[ -n "$XID" ] || { XID=$(flagsmith api "$A/experiments/" --input - --jq .id <<EOF
{"feature":$FID,"name":"NAME","hypothesis":"HYPOTHESIS",
 "metrics":[$M],
 "experiment_rollout":{"enabled":false,"rollout_percentage":100,
  "feature_state_value":{"type":"string","value":"control"},
  "multivariate_feature_state_values":[{"multivariate_feature_option":$OPT,"percentage_allocation":50}]}}
EOF
) && python "$S/scripts/state.py" log 3 "created id=$XID" "POST \$A/experiments/ feature=$FID"; }
python "$S/scripts/state.py" set metric_id=$MID experiment_id=$XID phase=3
```

`enabled:false` keeps the rollout dark until `start` (what the dashboard wizard does). Never use
`true` here, even though Flagsmith's coding-agent docs show it: an enabled rollout serves the variant
as soon as the experiment is created, before `start`.

## Phase 4: wire the code

Detect the stack and read **only** the matching adapter:
[JS/TS](references/adapter-js.md) (`flagsmith` in package.json),
[Python](references/adapter-python.md) (`flagsmith` in requirements or pyproject),
[GDScript/Liveforge](references/adapter-gdscript.md) (`project.godot` + `addons/liveforge/`).
Exposure where the variant is **shown**, conversion where `$EVENT` happens, control as the fallback
for any other value; names must equal `$F` and `$EVENT` exactly. Show `git diff --stat` and the
hunks; commit only if the human agrees (deploying is theirs). `state.py set phase=4 exposure_at=<file:line>`.

## Phase 5: verify bucketing

```sh
# preamble, then:
for i in $(seq 1 40); do flagsmith evaluate "$F" -e "$K" --identity "prove-it-check-$i" \
  --jq '"\(.variant) enabled=\(.enabled)"'; done | sort | uniq -c
```

Transient evaluation: no identities are stored. Expect both `control` and `$V` near the split
(50/50 of 40 lands in 13–27) and `enabled=false` before start. One variant only, or anything
else: stop and show `flagsmith flag get "$F"`. `state.py set phase=5`.

## Phase 6: start (gate `start`)

Ask: "Start experiment $XID in $ENV? The rollout goes live for <rollout>% of identities and the
flag locks." On yes, `approve start "…"`, then:

```sh
# preamble, then:
python "$S/scripts/state.py" need start &&
ST=$(flagsmith api "$A/experiments/$XID/start/" -X POST --jq .status) &&
python "$S/scripts/state.py" log 6 "$ST" "POST \$A/experiments/$XID/start/" &&
flagsmith evaluate "$F" -e "$K" --identity prove-it-check-1 --test --jq .variant &&
python "$S/scripts/state.py" set phase=6 started=$(date -u +%Y-%m-%dT%H:%M:%SZ)
```

`--test` exits non-zero if the flag is still disabled: then `pause` and investigate.

## Phase 7: monitor

```sh
# preamble, then:
flagsmith api "$A/experiments/$XID/results/refresh/" -X POST   # 202, silent. 429 "Expected available in N seconds": use the last result
flagsmith api "$A/experiments/$XID/results/" --jq "def share: 0.5; $(cat "$S/scripts/summary.jq")"
```

It prints n per arm and SRM, then per metric the rates, lift, 95 % CI, chance to win and a
verdict; never fetch the raw payload. `share` = the variant's pre-registered share: Flagsmith
2.295 returns no SRM for experiments, so the summary computes it (`(local)`). Results usually
compute within seconds; on `refresh pending` or `no results yet`, GET again (don't refresh).
Until the pre-registered stopping rule is met, report the summary and stop (the human resumes
later); never stop early because a result looks good. Then `state.py set phase=7`.

## Phase 8: decide and complete (gate `complete`)

Primary metric: chance to win > 95 % → ship the variant; < 5 % → keep control; else
inconclusive → recommend control (or keep running), said plainly. Flagsmith's chance to win already
follows each metric's `direction` (for a `down` metric it is the chance of a fall). So a guardrail
at < 5 % very likely moved the wrong way: it vetoes a win → recommend control and name the
trade-off. SRM p < 0.001 → don't decide, investigate. Show the summary, whether the CI crosses 0, guardrails, and the exact body:
`{"rollout_decision":"variant","rollout_variant":$OPT}` or `{"rollout_decision":"control"}`.
On yes, `approve complete "…"`, then:

```sh
# preamble, then:
D='{"rollout_decision":"variant","rollout_variant":'$OPT'}'   # or D='{"rollout_decision":"control"}'
python "$S/scripts/state.py" need complete || exit
R=$(echo "$D" | flagsmith api "$A/experiments/$XID/complete/" --input - --jq '"\(.status) \(.rollout_decision)"') &&
python "$S/scripts/state.py" log 8 "$R" "POST \$A/experiments/$XID/complete/ $D" phase=8
```

Re-run the phase 5 loop: every identity must now get the winner with `enabled=true`. Freeze the
results: one more `results/refresh/` (5 min after the last), GET until `final=true`, then save:
`flagsmith api "$A/experiments/$XID/results/" --jq .results > "experiments/$F/results.json"`.

## Phase 9: cleanup branch

```sh
git switch -c "prove-it/$F-cleanup"
```

Per the adapter's *Cleanup* section: keep the winning path; delete the losing path, the flag read
and the exposure call. Commit only those files plus `experiments/$F/results.json`
(`"Ship <winner> of $F (experiment $XID); remove losing path"`). Write the PR body (hypothesis,
summary lines, decision, pre-registration hash) to `.flagsmith-prove-it/pr.md` and **print, don't
run** `gh pr create --title "Ship <winner> of $F" --body-file .flagsmith-prove-it/pr.md`; run it
only if the human says so. Never push. The flag stays; after deploy the human may archive it
(`flagsmith feature update "$F" --archive`). `state.py set phase=9`.
