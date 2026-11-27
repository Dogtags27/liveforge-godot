"""Snapshot Flagsmith Experimentation results for the Patch Day experiments (stdlib only).

Reads the experiment ids from the flagsmith-prove-it state files and the admin key from
stack/.liveforge/credentials.json (the key is never printed or written). It can ask Flagsmith to
refresh first (allowed at most every 5 min). Then it writes one file per experiment to
experiments/onboarding/:
  results.json       the onboarding_style experiment
  aa_results.json    the aa_check A/A experiment
Each file holds Flagsmith's raw payload, the experiment's metric definitions, and a block labelled
`derived_by_liveforge` that applies the pre-registered decision rule. It also prints a summary.

  python -I tools/fetch_results.py [--refresh] [--env Development]

On direction: Flagsmith's chance_to_win is P(the variant is better), and "better" follows the
metric's own `direction`, so for a lower-is-better metric it is P(lift < 0)
(api/experimentation/services.py). Lift is always raw.
"""
import argparse
import json
import math
import os
import sys
import urllib.error
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
JOBS = {"results.json": ".flagsmith-prove-it", "aa_results.json": os.path.join(".flagsmith-prove-it", "aa_check")}
WIN, LOSS, SRM_ALERT = 0.95, 0.05, 0.001


def api(base, key, method, path):
    req = urllib.request.Request(base + path, method=method,
                                 headers={"Authorization": "Api-Key " + key, "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            raw = r.read()
            return r.status, json.loads(raw) if raw else None
    except urllib.error.HTTPError as e:
        return e.code, None


def srm_p(counts):
    """Chi-square goodness of fit against a 50/50 split (df = 1): p = erfc(sqrt(chi2 / 2))."""
    total = sum(counts)
    if len(counts) != 2 or total == 0:
        return None
    exp = total / 2.0
    chi2 = sum((c - exp) ** 2 / exp for c in counts)
    return math.erfc(math.sqrt(chi2 / 2.0))


def p_up(chance_to_win, direction):
    """P(lift > 0) recovered from Flagsmith's direction-adjusted chance_to_win."""
    return 1.0 - chance_to_win if direction == "down" else chance_to_win


def derive(results, metric_defs):
    """Applies the pre-registration: verdict per metric, guardrail breach, SRM block, decision."""
    payload = results.get("payload") or {}
    out = {"metrics": [], "srm": None, "decision": "collecting"}
    primary = None
    breached = []
    for m in payload.get("metrics", []):
        d = metric_defs.get(m.get("metric_id"), {})
        variants = m.get("variants", {})
        row = {"metric_id": m.get("metric_id"), "name": d.get("metric_name"), "aggregation": d.get("aggregation"),
               "direction": d.get("direction"), "expected_direction": d.get("expected_direction"),
               "arms": {k: {"n": int(v.get("n", 0)), "mean": (float(v.get("sum", 0)) / v["n"]) if v.get("n") else None}
                        for k, v in variants.items()}}
        for k, inf in (m.get("inference") or {}).items():
            if not inf:
                continue
            up = p_up(float(inf["chance_to_win"]), d.get("direction"))
            exp = d.get("expected_direction", "increase")
            p_hyp = 1.0 - up if exp in ("decrease", "not_increase") else up
            if exp in ("not_increase", "not_decrease"):
                p_harm = 1.0 - p_hyp
                verdict = "breached" if p_harm > WIN else "holds"
                if verdict == "breached":
                    breached.append(d.get("metric_name"))
                row["guardrail"] = {"variant": k, "p_wrong_way": p_harm, "verdict": verdict}
            else:
                verdict = "win" if p_hyp > WIN else "loss" if p_hyp < LOSS else "inconclusive"
                row["primary"] = {"variant": k, "p_expected_direction": p_hyp, "verdict": verdict}
                primary = primary or row
            row.update({"lift": inf["lift"], "ci_low": inf["ci_low"], "ci_high": inf["ci_high"],
                        "ci_crosses_zero": inf["ci_low"] < 0 < inf["ci_high"], "p_lift_positive": up})
        out["metrics"].append(row)
    first = (payload.get("metrics") or [{}])[0].get("variants", {})
    counts = [int(v.get("n", 0)) for v in first.values()]
    flagsmith_srm = payload.get("srm_p_value")
    out["srm"] = {"p": flagsmith_srm if flagsmith_srm is not None else srm_p(counts),
                  "source": "flagsmith" if flagsmith_srm is not None else "computed locally (chi-square vs 50/50)",
                  "counts": dict(zip(first.keys(), counts))}
    if primary is None:
        return out
    v = primary["primary"]["verdict"]
    if out["srm"]["p"] is not None and out["srm"]["p"] < SRM_ALERT:
        out["decision"] = "blocked: sample-ratio mismatch"
    elif v == "win" and breached:
        out["decision"] = "keep control: primary wins but guardrail breached (%s)" % ", ".join(breached)
    elif v == "win":
        out["decision"] = "ship %s (rollout decision = variant)" % primary["primary"]["variant"]
    elif v == "loss":
        out["decision"] = "keep control (loss)"
    else:
        out["decision"] = "keep control (inconclusive)"
    out["guardrails_breached"] = breached
    return out


def show(title, results, derived):
    print("== %s  as_of=%s  final=%s" % (title, results.get("as_of"), results.get("is_final")))
    for r in derived["metrics"]:
        arms = ", ".join("%s n=%d mean=%s" % (k, a["n"], "-" if a["mean"] is None else "%.4g" % a["mean"]) for k, a in r["arms"].items())
        print("  %s [%s, %s, expect %s]: %s" % (r["name"], r["aggregation"], r["direction"], r["expected_direction"], arms))
        if "lift" in r:
            tag = r.get("primary") or r.get("guardrail")
            print("    lift %+.1f%%  95%% CI [%+.1f%%, %+.1f%%]%s  P(lift>0)=%.3f  -> %s" % (
                r["lift"] * 100, r["ci_low"] * 100, r["ci_high"] * 100, " (crosses 0)" if r["ci_crosses_zero"] else "",
                r["p_lift_positive"], tag["verdict"]))
    s = derived["srm"]
    print("  SRM p = %s (%s) counts=%s" % ("n/a" if s["p"] is None else "%.4f" % s["p"], s["source"], s["counts"]))
    print("  decision (pre-registered rule): %s" % derived["decision"])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--refresh", action="store_true")
    ap.add_argument("--env", default="Development")
    a = ap.parse_args()
    with open(os.path.join(ROOT, "stack", ".liveforge", "credentials.json"), encoding="utf-8") as f:
        creds = json.load(f)
    base, key = creds["api_url_internal"], creds["master_api_key"]
    env_key = creds["environments"][a.env]["client_key"]
    out_dir = os.path.join(ROOT, "experiments", "onboarding")
    for filename, state_dir in JOBS.items():
        state_path = os.path.join(ROOT, state_dir, "state.json")
        if not os.path.exists(state_path):
            print("skip %s: no %s" % (filename, state_path))
            continue
        with open(state_path, encoding="utf-8") as f:
            xid = json.load(f).get("experiment_id")
        st, exp = api(base, key, "GET", "environments/%s/experiments/%s/" % (env_key, xid))
        if st != 200 or not exp:
            print("%s: experiment %s not readable (HTTP %s)" % (filename, xid, st))
            continue
        if a.refresh:
            api(base, key, "POST", "environments/%s/experiments/%s/results/refresh/" % (env_key, xid))
        st, res = api(base, key, "GET", "environments/%s/experiments/%s/results/" % (env_key, xid))
        results = (res or {}).get("results")
        if st != 200 or not results or not results.get("payload"):
            print("%s: no results yet (HTTP %s); refresh runs in the background, try again shortly" % (filename, st))
            continue
        defs = {m["metric"]: m for m in exp.get("metrics", [])}
        derived = derive(results, defs)
        snapshot = {"experiment": {k: exp.get(k) for k in ("id", "name", "hypothesis", "status", "started_at", "ended_at", "metrics")},
                    "environment": a.env, "flagsmith_results": results, "derived_by_liveforge": derived}
        with open(os.path.join(out_dir, filename), "w", encoding="utf-8") as f:
            json.dump(snapshot, f, indent=2)
            f.write("\n")
        show("%s: experiment %s (%s)" % (filename, xid, exp.get("status")), results, derived)


if __name__ == "__main__":
    sys.exit(main())
