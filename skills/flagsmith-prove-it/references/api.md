# Flagsmith calls used by flagsmith-prove-it

Checked against Flagsmith v2.295.2 (`api/experimentation/`) and Flagsmith CLI v2.0.0.
`$A` = `api/v1/environments/$K` (Admin API, needs environment-admin rights). There are no CLI
commands for metrics or experiments, so they go through `flagsmith api <path>`: the CLI adds
credentials, `--input -` reads the JSON body from stdin (POST is implied), `-X` sets the method,
`--jq` filters the response. A non-2xx response prints the body to stderr and exits 1.

## Preflight

| Call | Returns |
|---|---|
| `flagsmith api version/` (note: no `api/v1/`) | `{"image_tag":"2.295.2","experimentation_enabled":true,"is_saas":false,…}` |
| `flagsmith api "$A/warehouse-connections/"` | `[{"id","warehouse_type":"postgres","status":"connected","config":{"source":"flagsmith_database"},"total_events_received",…}]` (no pagination) |
| `POST $A/warehouse-connections/` `{"warehouse_type":"postgres","config":{"source":"flagsmith_database"}}` | self-hosted "Flagsmith database" warehouse (≥ 2.289). 409 if one exists. Docs call it "for evaluating experimentation". |

## Feature and variants (CLI)

- `flagsmith feature create F --value control --description "…"` creates the feature in **every**
  environment, disabled. `--json` prints `{"id","name","type","default_value","enabled","variants"}`.
- `flagsmith feature variant add F --key V --value V --weight 0`. Adding the first variant makes the
  feature multivariate. **Always pass `--weight 0`**: the server's default allocation is 100, which
  would put every identity in every environment (production included) on the variant at once.
  `control` is a reserved key. Keys are slugs, unique per feature.
- `flagsmith feature get F --json` → `variants: [{"id","value","weight","key"}]`. Exit 1 if missing.
- `flagsmith flag get F` shows this environment's state, weights and override counts.

## Metric

`POST $A/experiment-metrics/` (list: `GET`, paginated `{"count","results":[…]}`)
```json
{"name":"checkout_completed","description":"…","aggregation":"occurrence",
 "direction":"up","definition":{"version":1,"event":"checkout_completed"}}
```
- `aggregation`: `occurrence` (converted at least once: a rate), `count`, `sum`, `mean` (of event `value`).
- `direction`: `up` | `down` | `informational`. For `down`, chance to win is P(lift < 0).
- Only events **after an identity's first exposure** and inside the experiment window count.

## Experiment

`POST $A/experiments/` (list: `GET $A/experiments/?q=<name or feature>`, items have `feature.id`, `status`)
```json
{"feature":FID,"name":"…","hypothesis":"…",
 "metrics":[{"metric":MID,"expected_direction":"increase"}],
 "experiment_rollout":{"enabled":false,"rollout_percentage":100,
   "feature_state_value":{"type":"string","value":"control"},
   "multivariate_feature_state_values":[{"multivariate_feature_option":OPT,"percentage_allocation":50}]}}
```
- The feature must be multivariate. 409 `"An active experiment already exists for this feature."`.
- `expected_direction`: `increase` | `decrease` | `not_increase` | `not_decrease` (guardrails use the
  last two). The first metric listed is the primary one.
- Creating writes a rollout segment override and resets the environment's default allocations to
  control. `enabled:false` (what the dashboard wizard sends) keeps that override dark until start.
- `percentage_allocation` values are the variants' shares; control gets the rest (here 50 %).
- Status flow: `created → running ⇄ paused → completed`. `completed` is final.

| Call | Effect / response |
|---|---|
| `POST $A/experiments/{id}/start/` | `running`; enables the rollout override, locks the flag. 400 `Unable to transition…` if not `created`/`paused` |
| `POST $A/experiments/{id}/pause/` | `paused` (the safe "stop the bleeding" move; resumable) |
| `PATCH $A/experiments/{id}/rollout/` | change % / weights. Never re-weight a running experiment |
| `POST $A/experiments/{id}/results/refresh/` | 202 and queues a task. 429 `Expected available in N seconds` if < 5 min since last; 400 before start or once final |
| `GET $A/experiments/{id}/results/` | below. `{"results":null}` until the first refresh finishes |
| `POST $A/experiments/{id}/complete/` | `{"rollout_decision":"variant","rollout_variant":OPT}`, `{"rollout_decision":"control"}` or `{"rollout_decision":"disable"}`. Sets the environment default to the decision (enabled, winner at 100 %) and removes the rollout override. Needs ≥ 2.295.0 |

## Results payload

```
{"results":{"as_of","refresh_requested_at","last_error_at","is_final",
  "payload":{"srm_p_value",
    "metrics":[{"metric_id",
      "variants":{"control":{"n","sum","sum_squares"},"<V>":{…}},
      "inference":{"<V>":{"lift","ci_low","ci_high","chance_to_win"} | null},
      "conversions_timeseries"}],
    "exposures_timeseries"}}}
```
- `n` = exposed identities; for `occurrence`, `sum` = converted identities. `lift` is relative
  (0.12 = +12 %). `ci_low`/`ci_high` = 95 % credible interval. `chance_to_win` is 0–1.
- `inference` is `null` below **50 identities or 5 conversions per variant**. SRM is checked from 100
  identities; `srm_p_value < 0.001` means the split is broken.
- Identities exposed to more than one variant are quarantined (excluded).
- Decision thresholds (Flagsmith's): chance to win > 95 % winning, < 5 % losing, else inconclusive.

## Events (what the SDK adapters send)

`POST {api}/api/v1/events` (self-hosted; SaaS: `https://events.api.flagsmith.com/v1/events`),
header `X-Environment-Key: <client key>`:
```json
{"events":[{"event":"$flag_exposure","feature_name":"F","identifier":"u1","value":"<variant key>",
  "metadata":{"experiment_id":12},"timestamp":1795000000000},
 {"event":"checkout_completed","feature_name":null,"identifier":"u1","timestamp":1795000005000}]}
```
- `timestamp` in **ms**, ≤ 10 days old, ≤ 24 h ahead. `202 {"accepted":n,"rejected":[…]}`; 404 if the
  environment has no Flagsmith-database warehouse.
- Exposures count by exact `feature_name` and the experiment window, so `feature_name` must equal F.
