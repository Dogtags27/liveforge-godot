#!/usr/bin/env python3
"""State file and audit log for the flagsmith-prove-it skill. Stdlib only.

The state lives in .flagsmith-prove-it/state.json under the current directory
(override with PROVE_IT_DIR). It holds names, ids, approvals and a log of every
Flagsmith call. It never holds keys: anything that looks like one is redacted.

  state.py init ENV FEATURE VARIANT EVENT [--confirm-prod "QUOTE"]
  state.py show                    compact state, for resuming
  state.py env                     exports: eval "$(python state.py env)" (no keys)
  state.py set KEY=VALUE ...       e.g. phase=3 feature_id=7
  state.py log PHASE RESULT "CALL" [KEY=VALUE ...]
  state.py approve GATE "QUOTE"    gates: plan start complete (only after a human yes)
  state.py need GATE               exit 3 unless GATE was approved (chain writes behind it)
"""
import datetime
import json
import os
import re
import shlex
import sys

DIR = os.environ.get("PROVE_IT_DIR", ".flagsmith-prove-it")
PATH = os.path.join(DIR, "state.json")
GATES = ("plan", "start", "complete")
PROD = re.compile(r"prod", re.I)
SECRET = re.compile(r"[A-Za-z0-9]{20,}")
ENV_VARS = {"env": "ENV", "feature": "F", "variant": "V", "event": "EVENT",
            "feature_id": "FID", "option_id": "OPT", "metric_id": "MID",
            "experiment_id": "XID", "project": "FLAGSMITH_PROJECT",
            "api_url": "FLAGSMITH_API_URL", "guardrails": "GUARDRAILS"}


def now():
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def die(msg, code=2):
    print("state.py: " + msg, file=sys.stderr)
    sys.exit(code)


def load():
    if not os.path.exists(PATH):
        die("no state yet; run: state.py init ENV FEATURE VARIANT EVENT", 1)
    with open(PATH, encoding="utf-8") as f:
        return json.load(f)


def save(s):
    os.makedirs(DIR, exist_ok=True)
    tmp = PATH + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(s, f, indent=1)
        f.write("\n")
    os.replace(tmp, PATH)


def redact(text):
    return SECRET.sub("<redacted>", str(text))


def parse_kv(items):
    out = {}
    for item in items:
        if "=" not in item:
            die("expected KEY=VALUE, got %r" % item)
        k, v = item.split("=", 1)
        out[k] = int(v) if re.fullmatch(r"-?\d+", v) else redact(v)
    return out


def merge(s, kv):
    """Apply KEY=VALUE pairs; `phase` only moves forward, so re-running a phase is harmless."""
    if "phase" in kv and kv["phase"] < s.get("phase", 0):
        kv = {k: v for k, v in kv.items() if k != "phase"}
    s.update(kv)
    return kv


def compact(s):
    view = {k: v for k, v in s.items() if k not in ("calls", "approvals", "prod_confirmed")}
    view["approved"] = sorted(s.get("approvals", {}))
    view["calls"] = len(s.get("calls", []))
    if s.get("calls"):
        view["last_call"] = s["calls"][-1]
    return json.dumps(view, separators=(",", ":"))


def main(argv):
    if not argv:
        die(__doc__.strip(), 2)
    cmd, args = argv[0], argv[1:]
    if cmd == "init":
        confirm = None
        if "--confirm-prod" in args:
            i = args.index("--confirm-prod")
            confirm = args[i + 1] if i + 1 < len(args) else ""
            args = args[:i] + args[i + 2:]
        if len(args) != 4:
            die("usage: init ENV FEATURE VARIANT EVENT [--confirm-prod QUOTE]")
        env, feature, variant, event = args
        if variant == "control":
            die("'control' is reserved by Flagsmith; pick another variant key")
        if PROD.search(env) and not (confirm and confirm.strip()):
            die("environment %r looks like production. Stop and ask the human; "
                "re-run with --confirm-prod \"<their exact words>\" only if they "
                "explicitly confirm in chat." % env, 4)
        if os.path.exists(PATH):
            s = load()
            if (s.get("env"), s.get("feature")) != (env, feature):
                die("state already tracks %s/%s; finish it or set PROVE_IT_DIR"
                    % (s.get("env"), s.get("feature")))
        else:
            s = {"skill": "flagsmith-prove-it", "version": 1, "created": now(),
                 "env": env, "feature": feature, "variant": variant,
                 "event": event, "phase": 0, "approvals": {}, "calls": []}
        if confirm:
            s["prod_confirmed"] = {"at": now(), "quote": confirm}
        save(s)
        print(compact(s))
    elif cmd == "show":
        print(compact(load()))
    elif cmd == "env":
        s = load()
        print("export " + " ".join("%s=%s" % (var, shlex.quote(str(s[key])))
                                   for key, var in ENV_VARS.items() if s.get(key) not in (None, "")))
    elif cmd == "set":
        s = load()
        kv = merge(s, parse_kv(args))
        save(s)
        print("set " + " ".join("%s=%s" % i for i in kv.items()))
    elif cmd == "log":
        if len(args) < 3:
            die("usage: log PHASE RESULT \"CALL\" [KEY=VALUE ...]")
        s = load()
        kv = parse_kv(args[3:])
        s.setdefault("calls", []).append({
            "t": now(), "phase": int(args[0]), "result": redact(args[1]),
            "call": redact(args[2]), **({"set": kv} if kv else {})})
        merge(s, kv)
        save(s)
        print("logged #%d %s" % (len(s["calls"]), redact(args[1])))
    elif cmd == "approve":
        if len(args) != 2 or args[0] not in GATES or not args[1].strip():
            die("usage: approve {plan|start|complete} \"<the human's words>\"")
        s = load()
        s.setdefault("approvals", {})[args[0]] = {"at": now(), "quote": args[1]}
        save(s)
        print("approved %s" % args[0])
    elif cmd == "need":
        if len(args) != 1 or args[0] not in GATES:
            die("usage: need {plan|start|complete}")
        s = load()
        if PROD.search(s.get("env", "")) and "prod_confirmed" not in s:
            die("production environment without a recorded confirmation", 4)
        if args[0] not in s.get("approvals", {}):
            die("gate '%s' is not approved. Show the plan and ask the human." % args[0], 3)
    else:
        die("unknown command %r" % cmd)


if __name__ == "__main__":
    main(sys.argv[1:])
