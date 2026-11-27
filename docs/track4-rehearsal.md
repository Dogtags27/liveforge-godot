# Track 4 rehearsal: `flagsmith-prove-it`, end to end

**When:** Fri Nov 27 2026, 06:06–06:20 UTC.
**Who:** a coding agent (Claude Code), following [SKILL.md](../skills/flagsmith-prove-it/SKILL.md)
literally.

**Setup:**

| Item | Value |
|---|---|
| Server | self-hosted Flagsmith **2.295.2** at `http://127.0.0.1:8000` |
| CLI | Flagsmith CLI **v2.0.0** (Windows amd64 release binary, SHA-256 checked against `checksums.txt`) |
| Environment | **Playtest** (Development is reserved for the real Track 1 experiment) |
| Code repo | a throwaway git repo in a temp folder (a 25-line Python "checkout" app) |

**What was not real:**
- The traffic was simulated. The script is in the appendix.
- The three approval gates were answered by the agent under the rehearsal brief. Each recorded
  quote says "simulated human yes".
- Nothing was pushed, and no PR was opened.

All keys are shown as `$K` (the Playtest client key, held in a shell variable) or omitted. The CLI
authenticated with the Admin API key in `FLAGSMITH_API_KEY_127_0_0_1_8000`, read from
`stack/.liveforge/credentials.json` into the session environment only.

## Outcome

| | |
|---|---|
| Feature | `prove_it_rehearsal` (id 8), multivariate, variant key `treatment` (option id 2) |
| Metric | `prove_it_rehearsal_convert` (id 1): occurrence, up |
| Experiment | **id 1** in Playtest: created 06:07:50, started 06:08:18, completed 06:15:38 |
| Identities | control **113**, treatment **87** (200 simulated, all enrolled) |
| Conversions | control 14/113 = 12.4 %, treatment 35/87 = 40.2 % |
| Lift | **+224.7 %**, 95 % credible interval [+44.2 %, +405.2 %] (doesn't cross 0) |
| Chance to win | **99.3 %**: WINNING (> 95 %) |
| SRM | p = 0.066, computed by the skill (Flagsmith returned `null`; see fix 6). OK (≥ 0.001) |
| Decision | `{"rollout_decision":"variant","rollout_variant":2}` → `completed variant` |
| After complete | 40/40 sample identities get `treatment` with the flag enabled. In Playtest the environment default is `treatment=100` with no segment overrides. Development and Production are unchanged (disabled, `treatment=0`) |
| Cleanup | branch `prove-it/prove_it_rehearsal-cleanup`, commit `dd8b46d` deletes the "Buy now" path and the flag read; `gh pr create …` printed, not run |
| Audit log | 6 Flagsmith writes in `.flagsmith-prove-it/state.json`; 0 key-shaped strings in any file in the repo |

**Timing:** 13 min 33 s wall clock (06:06:25 → 06:19:58). About 9.5 minutes of that was Flagsmith's
5-minute minimum between result refreshes, which applies twice: once before the first readable
result, and once to freeze the final results. Every Flagsmith call took 1–5 s.

## Transcript (sanitised, compact)

Every call began with the SKILL.md preamble:

```sh
S="…/skills/flagsmith-prove-it"; eval "$(python "$S/scripts/state.py" env)"
K=$(flagsmith environment get "$ENV" --jq .api_key); A="api/v1/environments/$K"
exec 2> >(sed "s/$K/<key>/g" >&2)
```

### Phase 0: preflight (06:06:25, 1 s)

```text
$ python "$S/scripts/state.py" init Production prove_it_rehearsal treatment prove_it_rehearsal_convert
state.py: environment 'Production' looks like production. Stop and ask the human; re-run with
--confirm-prod "<their exact words>" only if they explicitly confirm in chat.          (exit 4)
$ python "$S/scripts/state.py" init Playtest prove_it_rehearsal treatment prove_it_rehearsal_convert
$ python "$S/scripts/state.py" set project=1 api_url=http://127.0.0.1:8000
$ flagsmith auth status | head -3
Instance            http://127.0.0.1:8000
Identity            Master API key
Organisations       Liveforge Demo (1)
$ flagsmith api version/ --jq '"\(.image_tag) experimentation=\(.experimentation_enabled) saas=\(.is_saas)"'
2.295.2 experimentation=true saas=false
$ flagsmith api "$A/warehouse-connections/" --jq 'map(.status) | join(",")'
connected
```

### Phase 1: dry run and pre-registration (06:06:32, 18 s)

```text
$ flagsmith feature get "$F" --jq '{id,type,variants:[…]}' 2>/dev/null || echo new
new
$ flagsmith api "$A/experiments/?q=$F" --jq '[.results[]|{id,name,status}]'
[]
$ flagsmith api "$A/experiment-metrics/" --jq '[.results[]|{id,name}]'
[]
```

`experiments/prove_it_rehearsal/PREREGISTRATION.md` was filled from the template:
- hypothesis: "Get it now" copy, conversion up ≥ 10 pp, within 1 h of synthetic traffic
- 50/50 split at 100 % rollout
- stopping rule: ≥ 60 identities per arm
- the dry-run table, with all 4 Flagsmith objects marked "create"

```text
$ python "$S/scripts/state.py" need plan
state.py: gate 'plan' is not approved. Show the plan and ask the human.          (exit 3)
$ python "$S/scripts/state.py" approve plan "Rehearsal brief: approved for Playtest only (simulated human yes)"
$ git add experiments/prove_it_rehearsal/PREREGISTRATION.md && git commit -m "Pre-register prove_it_rehearsal experiment"
$ python "$S/scripts/state.py" set prereg_commit=15a1523 phase=1
```

### Phase 2: flag and keyed variant (06:06:58; re-run 06:07:32, 2 s)

The first literal run surfaced two bugs (fixes 1 and 2 below):

```text
✓ Created feature prove_it_rehearsal (8)
Error: cannot iterate over: null                     ← `.variants[]` on a feature with no variants
✓ Added variant treatment (2) to prove_it_rehearsal
logged #2 created id=                                ← `variant add` prints no JSON
```

After the fix, a re-run of the phase reused both objects and wrote nothing:

```text
$ FID=$(flagsmith feature get "$F" --jq .id 2>/dev/null) || { …create… }
$ OPT=$(opt) ; [ -n "$OPT" ] || { flagsmith feature variant add "$F" --key "$V" --value "$V" --weight 0 && … }
set feature_id=8 option_id=2 phase=2
$ for e in Development Playtest Production; do flagsmith flag get "$F" -e <that env's key> --jq …; done
Development: enabled=false weights=treatment=0
Playtest: enabled=false weights=treatment=0
Production: enabled=false weights=treatment=0
```

### Phase 3: metric and experiment via `flagsmith api --input -` (06:07:48, 2 s)

```text
$ MID=$(flagsmith api "$A/experiment-metrics/" --input - --jq .id <<EOF
{"name":"prove_it_rehearsal_convert","aggregation":"occurrence","direction":"up","definition":{"version":1,"event":"prove_it_rehearsal_convert"}}
EOF
)
logged #3 created id=1
$ XID=$(flagsmith api "$A/experiments/" --input - --jq .id <<EOF
{"feature":8,"name":"prove-it rehearsal: checkout copy","hypothesis":"…",
 "metrics":[{"metric":1,"expected_direction":"increase"}],
 "experiment_rollout":{"enabled":false,"rollout_percentage":100,
  "feature_state_value":{"type":"string","value":"control"},
  "multivariate_feature_state_values":[{"multivariate_feature_option":2,"percentage_allocation":50}]}}
EOF
)
logged #4 created id=1
$ flagsmith api "$A/experiments/$XID/" --jq '{id,status,rollout:.experiment_rollout|{enabled,rollout_percentage}}'
{"id":1,"rollout":{"enabled":false,"rollout_percentage":100},"status":"created"}
```

### Phase 4: wire the code (06:07:59, 1 s)

`requirements.txt` contains `flagsmith`, so the agent read only `references/adapter-python.md`.
`git diff --stat`: `app.py | 12 ++++++++++--`.
- `enable_events=True` and `EventProcessorConfig(events_api_url=…/api/)`.
- `get_experiment_flag("prove_it_rehearsal", identifier=user_id)` in `render_checkout`, which
  returns "Get it now" for `treatment` and "Buy now" otherwise.
- `track_event("prove_it_rehearsal_convert", …)` in `on_purchase`.
- `py_compile` OK, committed.

### Phase 5: verify bucketing (06:08:05, 4 s for 40 transient evaluations)

```text
$ for i in $(seq 1 40); do flagsmith evaluate "$F" -e "$K" --identity "prove-it-check-$i" --jq '"\(.variant) enabled=\(.enabled)"'; done | sort | uniq -c
     20 control enabled=false
     20 treatment enabled=false
```

### Phase 6: start (06:08:17, 5 s)

```text
$ python "$S/scripts/state.py" need start                                  (exit 3 before approval)
$ python "$S/scripts/state.py" approve start "Rehearsal brief: start experiment 1 in Playtest (simulated human yes)"
$ ST=$(flagsmith api "$A/experiments/$XID/start/" -X POST --jq .status) && … log 6 "$ST" …
logged #5 running
$ flagsmith evaluate "$F" -e "$K" --identity prove-it-check-1 --test --jq .variant
treatment                                                                 (exit 0: the flag is on)
$ (tally again)
     20 control enabled=true
     20 treatment enabled=true                                            (same identities, same variants)
```

### Phase 7: monitor (06:08:53 → 06:14:25)

Before any traffic:

```text
$ flagsmith api "$A/experiments/$XID/results/refresh/" -X POST            (202, silent)
$ flagsmith api "$A/experiments/$XID/results/" --jq "…summary.jq…"
as_of 2026-11-27T06:08:54.252777Z final=false |  | SRM p=n/a
$ flagsmith api "$A/experiments/$XID/results/refresh/" -X POST
{"detail":"A refresh was requested recently. Try again later. Expected available in 300 seconds."}
Error: POST http://127.0.0.1:8000/api/v1/environments/<key>/experiments/1/results/refresh/ returned 429 Too Many Requests
```

The empty `|  |` led to fix 8: the summary now prints "no exposures yet (is the code deployed and
calling the exposure?)".

Synthetic traffic, 06:09:24, 5 s. The script evaluated 200 transient identities through
`POST /api/v1/identities/` and used the variant and experiment id Flagsmith returned:

```text
POST /api/v1/events -> 202 accepted=249 rejected=0
simulated (identities, conversions) per arm: {'control': (113, 14), 'treatment': (87, 35)} skipped: 0
```

At 06:14:08, once the 5-minute window had passed:

```text
$ flagsmith api "$A/experiments/$XID/results/refresh/" -X POST
$ flagsmith api "$A/experiments/$XID/results/" --jq "def share: 0.5; $(cat "$S/scripts/summary.jq")"
as_of 2026-11-27T06:08:54Z (refresh pending) final=false | …                 ← GET again, don't refresh
$ (GET again, 15 s later)
as_of 2026-11-27T06:14:09.274565Z final=false | control n=113, treatment n=87 | SRM p=n/a
metric 1 treatment vs control: 14/113=12.4% -> 35/87=40.2%; lift 224.7%, 95% CI [44.2%, 405.2%], chance to win 99.3% => WINNING
$ (same GET with the SRM fix, `def share: 0.5;` prefix)
as_of 2026-11-27T06:14:09.274565Z final=false | control n=113, treatment n=87 | SRM p=0.066 (local)
```

`SRM p=n/a` with 200 identities led to fix 6.

The stopping rule (≥ 60 per arm) was met, so the agent ran `state.py set phase=7`.

### Phase 8: decide and complete (06:15:37, 7 s; final refresh 06:19:24)

- Primary metric: chance to win 99.3 % > 95 %, so ship `treatment`.
- SRM p 0.066 ≥ 0.001.
- The CI doesn't cross 0.
- No guardrails.

```text
(gate test, unapproved: the phase-8 block in a subshell)
state.py: gate 'complete' is not approved. Show the plan and ask the human.    (exit 3; experiment still "running")
$ python "$S/scripts/state.py" approve complete "Rehearsal brief: complete experiment 1 in Playtest, ship treatment (simulated human yes)"
$ D='{"rollout_decision":"variant","rollout_variant":'$OPT'}'
$ python "$S/scripts/state.py" need complete || exit
$ R=$(echo "$D" | flagsmith api "$A/experiments/$XID/complete/" --input - --jq '"\(.status) \(.rollout_decision)"') && … log 8 …
logged #6 completed variant
$ (tally)
     40 treatment enabled=true
$ flagsmith flag get "$F" -e "$K" --jq …
enabled=true segment_overrides=0 weights=treatment=100
Development: enabled=false weights=treatment=0
Production: enabled=false weights=treatment=0
```

The results were still `is_final: false` right after `complete`, so phase 8 now ends with one more
refresh (fix 7). At 06:19:24:

```text
$ flagsmith api "$A/experiments/$XID/results/refresh/" -X POST ; (GET)
as_of 2026-11-27T06:15:38.895577Z (refresh pending) final=true | control n=113, treatment n=87 | SRM p=0.066 (local)
                                    ↑ spurious on final results → fix 8; the 06:20 re-run prints it without the marker
metric 1 treatment vs control: 14/113=12.4% -> 35/87=40.2%; lift 224.7%, 95% CI [44.2%, 405.2%], chance to win 99.3% => WINNING
$ flagsmith api "$A/experiments/$XID/results/" --jq .results > experiments/prove_it_rehearsal/results.json   (is_final: true)
$ flagsmith api "$A/experiments/$XID/results/refresh/" -X POST
{"detail":"Results are final for this completed experiment."}  (400)
```

### Phase 9: cleanup (06:16:03 → 06:19:58)

```text
$ git switch -c prove-it/prove_it_rehearsal-cleanup
(app.py: render_checkout now returns "Get it now"; get_experiment_flag and the "Buy now" path removed;
 track_event kept for analytics)
$ git add app.py experiments/prove_it_rehearsal/results.json && git commit -m "Ship treatment of prove_it_rehearsal (experiment 1); remove losing path"
dd8b46d Ship treatment of prove_it_rehearsal (experiment 1); remove losing path
fbfa4a8 Wire prove_it_rehearsal exposure and conversion
15a1523 Pre-register prove_it_rehearsal experiment
b15aedf Initial checkout app
gh pr create --title "Ship treatment of prove_it_rehearsal" --body-file .flagsmith-prove-it/pr.md   # printed, not run
```

### Resume check (06:21)

Phases 2 and 3 were extracted verbatim from SKILL.md and run again against the finished state.
They returned the same ids (feature 8, option 2, metric 1, experiment 1) and wrote nothing: the
audit log stayed at 6 calls.

## What following SKILL.md literally broke, and what changed

| # | Found in | Problem | Change |
|---|---|---|---|
| 1 | phase 1–2 | The CLI omits `variants` while a feature has none, so `.variants[]` failed with "cannot iterate over: null" | `(.variants // [])[]` |
| 2 | phase 2 | `feature variant add` prints only a stderr line, no JSON, so `--jq .id` gave an empty id (logged as `created id=`) | re-read the id with `feature get` (`opt()` helper); set state only if it's non-empty |
| 3 | preamble | The skill path contains spaces, and `S=/path/…` was unquoted | `S="…"` |
| 4 | preamble | On any non-2xx response the CLI prints `POST http://…/environments/<env key>/… returned 4xx`, which puts the key in the transcript | `exec 2> >(sed "s/$K/<key>/g" >&2)`, with exit codes preserved, plus "never add `2>&1`". A diagnostic command outside the skill used `2>&1` and showed the Playtest client key once in the session output (not in any file) |
| 5 | phase 8 (review) | `need complete &&` guarded only the next line, so the `complete` POST would have run without approval | `need complete \|\| exit` before the write. Tested: exit 3, experiment untouched |
| 6 | phase 7 | Flagsmith 2.295.2 returns `srm_p_value: null` for experiments. Its expected split comes from the environment default, which creating an experiment resets to control (variant share 0), so SRM is skipped (upstream TODO in `_expected_variant_shares`) | `summary.jq` computes chi-square SRM (df 1, `erfc(sqrt(χ²/2))`) from the pre-registered share passed as `def share: 0.5;`. Checked against Python: χ² = 3.38, p = 0.066 |
| 7 | phase 8 | `complete` doesn't freeze the results (`is_final: false`) | after complete, one more refresh (5 min after the last) gives `as_of = ended_at`, `final=true`; then save `results.json` |
| 8 | phase 7 | The summary printed `\| \|` with no exposures, and "(refresh pending)" on final results | explicit "no exposures yet" line; pending marker only while not final |
| 9 | phase 7 | The text said "about a minute": the task processor took about 1 s | "usually seconds; on pending, GET again (don't refresh)" |
| 10 | resume | A phase 3 re-run after `complete` would have created a second experiment (the lookup skips completed ones) | ids already in state win (`[ -n "$XID" ] \|\| …`) |
| 11 | state.py | `set` echoed the whole state (tokens); `show` echoed approval quotes; re-running a phase moved `phase` backwards; on SaaS an empty `api_url` would export `FLAGSMITH_API_URL=''` | one-line `set`; `show` lists gate names; `phase` only advances; empty values aren't exported |
| 12 | phase 3 | Free text in the JSON heredoc is shell-expanded | note: escape `"` and `$` |

## Appendix: the traffic simulator (rehearsal only, not part of the skill)

Stdlib Python, run as `python -I simulate_traffic.py stack/.liveforge/credentials.json Playtest
prove_it_rehearsal prove_it_rehearsal_convert 200 42`. It reads the client key at runtime and never
prints it. It keeps the SDK's order of evaluate, then expose, then convert. Its timestamps fall
after the experiment start, conversions 1–15 s after the exposure.

```python
import json, random, sys, time, urllib.request

CRED, ENV_NAME, FEATURE, EVENT = sys.argv[1:5]
N = int(sys.argv[5]) if len(sys.argv) > 5 else 200
SEED = int(sys.argv[6]) if len(sys.argv) > 6 else 42
RATES = {"control": 0.15}; DEFAULT_VARIANT_RATE = 0.35

cred = json.load(open(CRED, encoding="utf-8"))
API = cred["api_url_internal"].rstrip("/")
KEY = cred["environments"][ENV_NAME]["client_key"]        # in memory only
HEADERS = {"X-Environment-Key": KEY, "Content-Type": "application/json; charset=utf-8",
           "Flagsmith-SDK-User-Agent": "prove-it-rehearsal-sim/1.0"}

def post(path, body):
    req = urllib.request.Request(API + path, json.dumps(body).encode(), HEADERS, method="POST")
    with urllib.request.urlopen(req, timeout=10) as resp:
        return resp.status, json.loads(resp.read() or b"null")

rng, now = random.Random(SEED), int(time.time() * 1000)
events, tally, skipped = [], {}, 0
for i in range(1, N + 1):
    ident = "pi-rehearsal-%03d" % i
    _, data = post("/identities/", {"identifier": ident, "transient": True})
    flag = next(f for f in data["flags"] if f["feature"]["name"] == FEATURE)
    exp = (flag.get("metadata") or {}).get("experiment") or {}
    if not (flag["enabled"] and exp.get("in_experiment") and flag.get("variant")):
        skipped += 1; continue
    variant, ts = flag["variant"], now - 20_000 + i
    events.append({"event": "$flag_exposure", "feature_name": FEATURE, "identifier": ident,
                   "value": variant, "metadata": {"experiment_id": exp["id"],
                   "sdk_version": "prove-it-rehearsal-sim/1.0"}, "timestamp": ts})
    t = tally.setdefault(variant, [0, 0]); t[0] += 1
    if rng.random() < RATES.get(variant, DEFAULT_VARIANT_RATE):
        t[1] += 1
        events.append({"event": EVENT, "feature_name": None, "identifier": ident,
                       "timestamp": ts + rng.randint(1_000, 15_000)})

status, body = post("/events", {"events": events})
print("POST /api/v1/events -> %s accepted=%s rejected=%d" % (status, body.get("accepted"), len(body.get("rejected", []))))
print("simulated (identities, conversions) per arm:", {k: tuple(v) for k, v in sorted(tally.items())}, "skipped:", skipped)
```
