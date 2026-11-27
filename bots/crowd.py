#!/usr/bin/env python3
"""Bot crowd for the Patch Day onboarding experiment (Track 1).

Spawns N headless Godot sessions of the real game (res://demo/patch_day/main.tscn), at most K at a
time. Each session gets a fresh identity `bot-<uuid4>`, the trait `cohort=bot`, no flag cache, and
runs the variant-blind bot controller (`--bot`). Sessions send their own events to Flagsmith; the
Flagsmith results page is the source of truth. This script only writes a local sanity-check CSV
(bots/out/sessions.csv) and prints a short summary.

The client environment key is read at runtime from stack/.liveforge/credentials.json (written by
the stack bootstrap) and is never printed.

Environments: Playtest (the default) is for smoke and A/A runs. Development is reserved for the real
experiment, so it must be chosen explicitly with both `--env Development` and `--real-experiment`.

Examples:
  python bots/crowd.py -n 6                                          # smoke run on Playtest
  python bots/crowd.py -n 600 -k 12 --env Development --real-experiment   # the real experiment traffic
Stdlib only; works on Windows, macOS and Linux.
"""
from __future__ import annotations

import argparse
import concurrent.futures as cf
import csv
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import uuid
from collections import Counter, defaultdict
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
SCENE = "res://demo/patch_day/main.tscn"
CREDENTIALS = REPO / "stack" / ".liveforge" / "credentials.json"
OUT_DIR = Path(__file__).resolve().parent / "out"
RESULT_PREFIX = "[bot] RESULT "
RESERVED_ENV = "development"
CSV_FIELDS = [
    "identity", "profile", "outcome", "seconds", "exit_code", "deaths", "knows_goal", "knows_dash",
    "events_accepted", "event_failures", "live", "drained", "wall_seconds",
]


def find_godot(explicit: str | None) -> str:
    """--godot, then $GODOT, then .tools/godot (repo or its parent), then PATH."""
    for candidate in (explicit, os.environ.get("GODOT")):
        if candidate:
            if Path(candidate).is_file():
                return str(Path(candidate))
            sys.exit(f"Godot not found at {candidate!r}")
    patterns = {
        "win32": ["Godot_v*_console.exe", "Godot_v*.exe"],
        "darwin": ["Godot*.app/Contents/MacOS/Godot"],
    }.get(sys.platform, ["Godot_v*_linux.x86_64", "Godot_v*_linux.arm64", "godot*"])
    for root in (REPO / ".tools" / "godot", REPO.parent / ".tools" / "godot"):
        if not root.is_dir():
            continue
        for pattern in patterns:
            hits = sorted((p for p in root.rglob(pattern) if p.is_file()), reverse=True)
            if hits:
                return str(hits[0])
    for name in ("godot", "godot4"):
        found = shutil.which(name)
        if found:
            return found
    sys.exit("Godot not found. Pass --godot, set GODOT, or unzip Godot 4.7.2 into .tools/godot/.")


def load_credentials(env_name: str) -> tuple[str, str]:
    if not CREDENTIALS.is_file():
        sys.exit(f"No {CREDENTIALS}. Start and bootstrap the stack first (see stack/README.md).")
    creds = json.loads(CREDENTIALS.read_text(encoding="utf-8"))
    envs = creds.get("environments", {})
    match = next((v for k, v in envs.items() if k.lower() == env_name.lower()), None)
    if not match or not match.get("client_key"):
        sys.exit(f"No client key for environment {env_name!r}; known: {', '.join(envs)}")
    api = creds.get("api_url_internal") or creds.get("api_url")
    return api, match["client_key"]


def isolated_env(tmp: Path) -> dict[str, str]:
    """Give each instance its own user:// so concurrent sessions don't share Liveforge's event queue."""
    env = dict(os.environ)
    if sys.platform == "win32":
        env["APPDATA"] = str(tmp)
    elif sys.platform != "darwin":
        env["XDG_DATA_HOME"] = str(tmp)
    return env


def run_session(godot: str, api: str, key: str, args: argparse.Namespace, log_dir: Path) -> dict:
    identity = f"bot-{uuid.uuid4()}"
    cmd = [
        godot, "--headless", "--path", str(REPO), SCENE, "--",
        f"--liveforge-api-url={api}", f"--liveforge-env-key={key}",
        f"--liveforge-identity={identity}", f"--liveforge-trait=cohort={args.cohort}",
        "--liveforge-no-cache", f"--liveforge-refresh={args.refresh}",
        "--bot", f"--bot-speed={args.bot_speed}",
        f"--bot-max-seconds={args.max_seconds}",
    ]
    tmp = Path(tempfile.mkdtemp(prefix="pd-bot-"))
    started = time.monotonic()
    row = {"identity": identity, "profile": "", "outcome": "error", "seconds": "", "exit_code": "",
           "deaths": "", "knows_goal": "", "knows_dash": "", "events_accepted": 0, "event_failures": "", "live": False,
           "drained": False, "wall_seconds": 0.0}
    timeout = args.max_seconds / max(args.bot_speed, 0.25) + 60
    output = ""
    try:
        proc = subprocess.run(cmd, cwd=REPO, env=isolated_env(tmp), capture_output=True, text=True,
                              encoding="utf-8", errors="replace", timeout=timeout)
        output = proc.stdout + proc.stderr
        row["exit_code"] = proc.returncode
        for line in proc.stdout.splitlines():
            if line.startswith(RESULT_PREFIX):
                res = json.loads(line[len(RESULT_PREFIX):])
                row.update({k: res.get(k, row.get(k)) for k in
                            ("profile", "outcome", "seconds", "deaths", "knows_goal", "knows_dash",
                             "events_accepted", "live", "drained")})
                row["event_failures"] = ";".join(res.get("event_failures", []))
    except subprocess.TimeoutExpired as exc:
        row["outcome"] = "process_timeout"
        output = (exc.stdout or "") if isinstance(exc.stdout, str) else ""
    finally:
        row["wall_seconds"] = round(time.monotonic() - started, 1)
        shutil.rmtree(tmp, ignore_errors=True)
    if row["outcome"] in ("error", "process_timeout") or row["event_failures"] or not row["drained"]:
        log_dir.mkdir(parents=True, exist_ok=True)
        (log_dir / f"{identity}.log").write_text(output.replace(key, "<client-key>"), encoding="utf-8")
    return row


def summarize(rows: list[dict], env_name: str, wall: float) -> None:
    n = len(rows)
    outcomes = Counter(r["outcome"] for r in rows)
    print(f"\n{n} sessions against {env_name} in {wall:.0f} s")
    print("  outcomes: " + ", ".join(f"{k} {v}" for k, v in outcomes.most_common()))
    by_profile: dict[str, list[dict]] = defaultdict(list)
    for r in rows:
        by_profile[r["profile"] or "?"].append(r)
    for name in sorted(by_profile):
        group = by_profile[name]
        done = [r for r in group if r["outcome"] == "complete"]
        times = [float(r["seconds"]) for r in done if r["seconds"] != ""]
        mean = f", mean time {sum(times) / len(times):.1f} s" if times else ""
        print(f"  {name:<7} {len(group):>4} sessions, {len(done)} complete{mean}")
    accepted = sum(int(r["events_accepted"] or 0) for r in rows)
    failed = [r for r in rows if r["event_failures"]]
    undrained = [r for r in rows if not r["drained"]]
    not_live = [r for r in rows if not r["live"]]
    print(f"  events accepted: {accepted}; sessions with event failures: {len(failed)}; "
          f"not drained: {len(undrained)}; flags not live: {len(not_live)}")
    print("  Source of truth: the experiment's results page in Flagsmith (this CSV is a sanity check).")


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("-n", "--sessions", type=int, default=6, help="number of sessions (default 6)")
    ap.add_argument("-k", "--concurrency", type=int, default=os.cpu_count() or 4,
                    help="sessions at once (default: CPU count)")
    ap.add_argument("--env", default="Playtest",
                    help="Flagsmith environment in credentials.json (default Playtest; Development needs --real-experiment)")
    ap.add_argument("--real-experiment", action="store_true",
                    help="required with --env Development, which is reserved for the real experiment")
    ap.add_argument("--godot", help="Godot 4.7 executable (else $GODOT, .tools/godot, PATH)")
    ap.add_argument("--api-url", help="override the API URL from credentials.json")
    ap.add_argument("--cohort", default="bot", help="value of the cohort trait (default bot)")
    ap.add_argument("--bot-speed", type=float, default=4.0, help="game speed multiplier (default 4)")
    ap.add_argument("--max-seconds", type=float, default=240.0, help="session cap in game seconds (default 240)")
    ap.add_argument("--refresh", type=float, default=30.0,
                    help="seconds between flag refreshes per session (--liveforge-refresh, default 30)")
    ap.add_argument("--out", type=Path, default=OUT_DIR / "sessions.csv", help="CSV path (default bots/out/sessions.csv)")
    ap.add_argument("--append", action="store_true", help="append to the CSV instead of overwriting it")
    args = ap.parse_args()

    if args.env.lower() == RESERVED_ENV and not args.real_experiment:
        sys.exit("Development is reserved for the real experiment. Use the default Playtest for smoke/A-A runs, "
                 "or add --real-experiment to send real experiment traffic.")
    if args.env.lower() == RESERVED_ENV:
        print("REAL EXPERIMENT TRAFFIC: sessions will be counted in the Development experiment.")
    godot = find_godot(args.godot)
    api, key = load_credentials(args.env)
    api = args.api_url or api
    k = max(1, min(args.concurrency, args.sessions))
    print(f"Patch Day bot crowd: {args.sessions} sessions, {k} at a time, env={args.env}, api={api}")
    print(f"Godot: {godot}")

    args.out.parent.mkdir(parents=True, exist_ok=True)
    log_dir = args.out.parent / "logs"
    new_file = not args.append or not args.out.exists()
    lock = threading.Lock()
    rows: list[dict] = []
    started = time.monotonic()
    with open(args.out, "a" if args.append else "w", newline="", encoding="utf-8") as fh:
        writer = csv.DictWriter(fh, fieldnames=CSV_FIELDS, extrasaction="ignore")
        if new_file:
            writer.writeheader()
        with cf.ThreadPoolExecutor(max_workers=k) as pool:
            futures = [pool.submit(run_session, godot, api, key, args, log_dir) for _ in range(args.sessions)]
            try:
                for i, fut in enumerate(cf.as_completed(futures), 1):
                    row = fut.result()
                    with lock:
                        rows.append(row)
                        writer.writerow(row)
                        fh.flush()
                    print(f"  [{i}/{args.sessions}] {row['identity']} {row['profile'] or '?':<7} "
                          f"{row['outcome']:<14} t={row['seconds']} exit={row['exit_code']} "
                          f"events={row['events_accepted']}{' FAIL ' + row['event_failures'] if row['event_failures'] else ''}")
            except KeyboardInterrupt:
                print("Interrupted; waiting for running sessions to finish…")
                for f in futures:
                    f.cancel()
                raise
    summarize(rows, args.env, time.monotonic() - started)
    print(f"CSV: {args.out}")
    bad = [r for r in rows if r["outcome"] in ("error", "process_timeout") or r["event_failures"]]
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
