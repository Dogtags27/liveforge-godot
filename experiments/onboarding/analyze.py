"""Secondary analysis of the Patch Day bot cohort (stdlib only). Not pre-registered: the binding
result is Flagsmith's (results.json). This script reproduces the numbers in ANALYSIS.md §4.

1. Reads the crowd's per-session CSV (bots/out/real_sessions.csv by default). The bots are
   variant-blind, so the CSV holds no variant.
2. After the run, looks up each identity's assigned variants with read-only SDK calls
   (GET identities/?identifier=..., the same hashing the game saw), using the public client key.
3. Writes bot_sessions.csv (one row per session, variants joined) and secondary.json, and
   prints the tables.

  python -I experiments/onboarding/analyze.py [--csv PATH] [--env Development] [--offline]

--offline re-runs the tables from an existing bot_sessions.csv without calling Flagsmith.
"""
import argparse
import csv
import json
import math
import os
import sys
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
FEATURE, AA = "onboarding_style", "aa_check"
COLUMNS = ["identity", "profile", "onboarding_style", "aa_check", "outcome", "seconds", "deaths",
           "knows_goal", "knows_dash", "events_accepted"]
Z = 1.959963984540054  # two-sided 95 % normal quantile


def lookup(base, env_key, identity):
    url = base + "identities/?" + urllib.parse.urlencode({"identifier": identity})
    req = urllib.request.Request(url, headers={"X-Environment-Key": env_key})
    with urllib.request.urlopen(req, timeout=30) as r:
        flags = {f["feature"]["name"]: f for f in json.load(r)["flags"]}
    out = {}
    for name in (FEATURE, AA):
        f = flags.get(name) or {}
        meta = ((f.get("metadata") or {}).get("experiment") or {})
        out[name] = f.get("variant") if meta.get("in_experiment") else ""
    return out


def join(csv_path, env):
    with open(os.path.join(ROOT, "stack", ".liveforge", "credentials.json"), encoding="utf-8") as f:
        creds = json.load(f)
    base, env_key = creds["api_url_internal"], creds["environments"][env]["client_key"]
    with open(csv_path, encoding="utf-8") as f:
        rows = [r for r in csv.DictReader(f)]
    live = [r for r in rows if r.get("live") == "True"]
    with ThreadPoolExecutor(8) as pool:
        variants = list(pool.map(lambda r: lookup(base, env_key, r["identity"]), live))
    joined = []
    for r, v in zip(live, variants):
        joined.append({**{k: r.get(k, "") for k in COLUMNS if k not in v}, **v})
    with open(os.path.join(HERE, "bot_sessions.csv"), "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=COLUMNS)
        w.writeheader()
        for r in sorted(joined, key=lambda r: r["identity"]):
            w.writerow({k: r.get(k, "") for k in COLUMNS})
    return joined, len(rows) - len(live)


def prop_diff(k1, n1, k0, n0):
    """Difference of proportions (arm 1 - arm 0) with a Wald 95 % interval."""
    p1, p0 = k1 / n1, k0 / n0
    se = math.sqrt(p1 * (1 - p1) / n1 + p0 * (1 - p0) / n0)
    return p1 - p0, p1 - p0 - Z * se, p1 - p0 + Z * se


def mean_diff(a, b):
    """Welch difference of means (a - b) with a normal 95 % interval."""
    ma, mb = sum(a) / len(a), sum(b) / len(b)
    va = sum((x - ma) ** 2 for x in a) / (len(a) - 1)
    vb = sum((x - mb) ** 2 for x in b) / (len(b) - 1)
    se = math.sqrt(va / len(a) + vb / len(b))
    return ma, mb, ma - mb, ma - mb - Z * se, ma - mb + Z * se


def was_exposed(r):
    """True if the session sent its two exposures. A session sends room_1_complete + room_1_time
    on completion or quit_before_room_1 otherwise, plus one room_1_death per death. Sessions whose
    flags arrived after the onboarding's 3 s wait show the default screen and correctly send no
    exposure, so Flagsmith leaves them out; this does the same."""
    base = (2 if r["outcome"] == "complete" else 1) + int(r["deaths"] or 0)
    return int(r["events_accepted"] or 0) >= base + 2


def tables(rows, not_live):
    assigned = [r for r in rows if r["onboarding_style"]]
    exposed = [r for r in assigned if was_exposed(r)]
    unexposed = [r for r in assigned if not was_exposed(r)]
    arms = {"control": [r for r in exposed if r["onboarding_style"] == "control"],
            "learn_by_doing": [r for r in exposed if r["onboarding_style"] == "learn_by_doing"]}
    done = lambda rs: [r for r in rs if r["outcome"] == "complete"]
    out = {"sessions_live": len(rows), "sessions_not_live": not_live,
           "exposed": {k: len(v) for k, v in arms.items()},
           "assigned_not_exposed": {k: {o: sum(1 for r in unexposed if r["onboarding_style"] == k and r["outcome"] == o)
                                        for o in sorted({r["outcome"] for r in unexposed})}
                                    for k in ("control", "learn_by_doing")}}
    c, t = arms["control"], arms["learn_by_doing"]
    d = prop_diff(len(done(t)), len(t), len(done(c)), len(c))
    out["completion"] = {k: {"n": len(v), "complete": len(done(v)), "rate": len(done(v)) / len(v)} for k, v in arms.items()}
    out["completion_diff_pp"] = {"diff": d[0] * 100, "ci_low": d[1] * 100, "ci_high": d[2] * 100}
    out["outcomes"] = {k: {o: sum(1 for r in v if r["outcome"] == o) for o in sorted({r["outcome"] for r in exposed})}
                       for k, v in arms.items()}
    tc = [float(r["seconds"]) for r in done(c)]
    tt = [float(r["seconds"]) for r in done(t)]
    m = mean_diff(tt, tc)
    out["completer_time_s"] = {"control_mean": m[1], "learn_by_doing_mean": m[0], "diff": m[2],
                               "ci_low": m[3], "ci_high": m[4], "relative": m[2] / m[1]}
    out["by_profile"] = {}
    for p in ("novice", "casual", "expert"):
        row = {}
        for k, v in arms.items():
            vp = [r for r in v if r["profile"] == p]
            dp = done(vp)
            row[k] = {"n": len(vp), "complete": len(dp), "rate": len(dp) / len(vp) if vp else None,
                      "completer_mean_s": sum(float(r["seconds"]) for r in dp) / len(dp) if dp else None}
        out["by_profile"][p] = row
    aa = {k: [r for r in exposed if r["aa_check"] == k] for k in ("control", "b")}
    da = prop_diff(len(done(aa["b"])), len(aa["b"]), len(done(aa["control"])), len(aa["control"]))
    out["aa_completion"] = {k: {"n": len(v), "complete": len(done(v))} for k, v in aa.items()}
    out["aa_completion_diff_pp"] = {"diff": da[0] * 100, "ci_low": da[1] * 100, "ci_high": da[2] * 100}
    # Independence of the two flags: onboarding arm x A/A arm counts.
    tab = {k: {a: sum(1 for r in v if r["aa_check"] == a) for a in ("control", "b")} for k, v in arms.items()}
    out["crosstab_onboarding_x_aa"] = tab
    n = sum(sum(r.values()) for r in tab.values())
    cols = {a: sum(tab[k][a] for k in tab) for a in ("control", "b")}
    chi2 = sum((tab[k][a] - sum(tab[k].values()) * cols[a] / n) ** 2 / (sum(tab[k].values()) * cols[a] / n)
               for k in tab for a in cols)
    out["independence_chi2"] = {"chi2": chi2, "p": math.erfc(math.sqrt(chi2 / 2.0))}  # df = 1
    return out


def show(s):
    print("live sessions %d (not live: %d), exposed %s, assigned but not exposed %s" % (
        s["sessions_live"], s["sessions_not_live"], s["exposed"], s["assigned_not_exposed"]))
    for k, v in s["completion"].items():
        print("  %-15s complete %d/%d = %.1f%%  outcomes %s" % (k, v["complete"], v["n"], v["rate"] * 100, s["outcomes"][k]))
    d = s["completion_diff_pp"]
    print("  completion difference %+.1f pp, 95%% CI [%+.1f, %+.1f] (Wald)" % (d["diff"], d["ci_low"], d["ci_high"]))
    t = s["completer_time_s"]
    print("  completers' room time: control %.2f s, learn_by_doing %.2f s, diff %+.2f s [%+.2f, %+.2f] (%+.0f%%)" % (
        t["control_mean"], t["learn_by_doing_mean"], t["diff"], t["ci_low"], t["ci_high"], t["relative"] * 100))
    for p, row in s["by_profile"].items():
        print("  %-7s " % p + "  ".join("%s %d/%d (%s) %s" % (
            k, v["complete"], v["n"], "-" if v["rate"] is None else "%.0f%%" % (v["rate"] * 100),
            "-" if v["completer_mean_s"] is None else "%.1f s" % v["completer_mean_s"]) for k, v in row.items()))
    a = s["aa_completion_diff_pp"]
    print("  A/A: %s, diff %+.1f pp [%+.1f, %+.1f]" % (s["aa_completion"], a["diff"], a["ci_low"], a["ci_high"]))
    print("  onboarding x aa_check: %s  independence chi2 = %.2f, p = %.3f" % (
        s["crosstab_onboarding_x_aa"], s["independence_chi2"]["chi2"], s["independence_chi2"]["p"]))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--csv", default=os.path.join(ROOT, "bots", "out", "real_sessions.csv"))
    ap.add_argument("--env", default="Development")
    ap.add_argument("--offline", action="store_true")
    a = ap.parse_args()
    if a.offline:
        with open(os.path.join(HERE, "bot_sessions.csv"), encoding="utf-8") as f:
            rows = list(csv.DictReader(f))
        try:
            with open(os.path.join(HERE, "secondary.json"), encoding="utf-8") as f:
                not_live = json.load(f)["sessions_not_live"]
        except (OSError, KeyError, ValueError):
            not_live = 0
    else:
        rows, not_live = join(a.csv, a.env)
    s = tables(rows, not_live)
    with open(os.path.join(HERE, "secondary.json"), "w", encoding="utf-8") as f:
        json.dump(s, f, indent=2)
        f.write("\n")
    show(s)


if __name__ == "__main__":
    sys.exit(main())
