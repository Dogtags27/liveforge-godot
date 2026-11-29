"""Patch Day Live Ops: the judge-facing live dashboard's backend (demo only, stdlib only).

Serves, behind Caddy at https://<play domain>/live-api/:
  GET  /state     live stats (players, rooms, funnel, events per minute, platforms), the Track 1
                  experiment, current control values, recent activity. Cached for a few seconds.
  POST /control   {"key": ..., "value": ...}: one allow-listed game control, validated and clamped,
                  written to Flagsmith as a real feature state (or segment rule) through the Admin API.
  POST /reset     every control back to its seeded default.

Safety, by design:
  - The Flagsmith admin key stays on the server (read from the mounted credentials file).
  - Only the controls in CONTROLS can change, within their ranges. Nothing can be deleted, no
    experiment can be completed, and the onboarding experiment's flags are not exposed.
  - Writes are rate-limited per client and globally; every change goes to the activity feed.
  - Stats come from a read-only Postgres role that can only SELECT the two event tables.
"""
import collections
import hashlib
import json
import math
import os
import subprocess
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

API = os.environ.get("FLAGSMITH_API", "http://flagsmith:8000/api/v1/")
CREDENTIALS = os.environ.get("LIVEFORGE_CREDENTIALS", "/run/liveforge/credentials.json")
ENV_NAME = os.environ.get("LIVEOPS_ENVIRONMENT", "Development")
PG = {"host": os.environ.get("LIVEOPS_DB_HOST", "postgres"), "db": "flagsmith", "user": "liveops_ro",
      "password": os.environ.get("LIVEOPS_DB_PASSWORD", "")}
PORT = int(os.environ.get("LIVEOPS_PORT", "8080"))
STATE_TTL = 3.0
WRITES_PER_CLIENT_PER_MIN = 20
WRITES_GLOBAL_PER_MIN = 120

# key -> how it maps onto Flagsmith. "value": env default value; "enabled": env default on/off;
# "tuning": one number inside the room_tuning JSON; "rollout": the new_rooms_rollout segment's %.
CONTROLS = {
    "player_speed": {"kind": "value", "feature": "player_speed", "type": "int", "min": 120, "max": 360, "default": 220, "label": "Hero speed"},
    "boss_speed": {"kind": "value", "feature": "boss_speed", "type": "int", "min": 40, "max": 320, "default": 140, "label": "Crab boss speed"},
    "dash_enabled": {"kind": "enabled", "feature": "dash_enabled", "default": True, "label": "Dash"},
    "patch_notes_enabled": {"kind": "enabled", "feature": "patch_notes_enabled", "default": True, "label": "Patch-note toasts"},
    "heart_pickups": {"kind": "enabled", "feature": "heart_pickups", "default": True, "label": "Heart potions"},
    "story_enabled": {"kind": "enabled", "feature": "story_enabled", "default": True, "label": "Story slides"},
    "difficulty": {"kind": "value", "feature": "difficulty", "type": "choice", "choices": ["normal", "hard"], "default": "normal", "label": "Difficulty (everyone)"},
    "new_rooms_rollout": {"kind": "rollout", "segment": "new_rooms_rollout", "min": 0, "max": 100, "default": 100, "label": "New rooms rollout %"},
    "bat_speed": {"kind": "tuning", "room": "hall", "field": "bat_speed", "min": 40, "max": 300, "default": 120, "label": "Bat speed"},
    "fire_interval": {"kind": "tuning", "room": "gallery", "field": "fire_interval", "min": 0.8, "max": 5.0, "default": 2.2, "label": "Caster fire interval (s)"},
    "burst_count": {"kind": "tuning", "room": "keep", "field": "burst_count", "min": 0, "max": 16, "default": 8, "label": "Warden bolt ring"},
    "live_event": {"kind": "event", "feature": "live_event", "default": False, "label": "Live event"},
}
EVENT_VALUE = {"title": "Judges' Weekend", "banner": "Double crystals for everyone!", "crystal_multiplier": 2}
DEFAULT_TUNING = {"hall": {"bat_speed": 120, "slime_speed": 62}, "gallery": {"fire_interval": 2.2, "bolt_speed": 150, "slime_speed": 62},
                  "keep": {"warden_speed": 118, "burst_count": 8, "bolt_speed": 150, "slime_speed": 62}}

_lock = threading.Lock()
_cache = {"at": 0.0, "state": None}
_activity = collections.deque(maxlen=40)
_writes = collections.defaultdict(collections.deque)
_ids = {}


# --- Flagsmith ----------------------------------------------------------------------------------

def _creds():
    with open(CREDENTIALS, encoding="utf-8") as f:
        return json.load(f)


def admin(method, path, body=None):
    c = _creds()
    req = urllib.request.Request(API + path, method=method, data=None if body is None else json.dumps(body).encode(),
                                 headers={"Authorization": "Api-Key " + c["master_api_key"], "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=15) as r:
            raw = r.read()
            return r.status, (json.loads(raw) if raw else None)
    except urllib.error.HTTPError as e:
        return e.code, None


def env_key():
    return _creds()["environments"][ENV_NAME]["client_key"]


def project_id():
    return int(_creds()["project_id"])


def feature_ids():
    if not _ids:
        st, d = admin("GET", f"projects/{project_id()}/features/?page_size=200")
        for f in (d or {}).get("results", []):
            _ids[f["name"]] = f["id"]
    return _ids


def env_state(feature):
    fid = feature_ids().get(feature)
    if fid is None:
        return None
    st, d = admin("GET", f"environments/{env_key()}/featurestates/?feature={fid}")
    for s in (d or {}).get("results", []):
        if s.get("feature_segment") is None and s.get("identity") is None:
            return s
    return None


def segment(name):
    st, d = admin("GET", f"projects/{project_id()}/segments/?page_size=100")
    for s in (d or {}).get("results", []):
        if s.get("name") == name:
            return s
    return None


def _split_condition(seg):
    for rule in seg.get("rules", []):
        for sub in rule.get("rules", []):
            for cond in sub.get("conditions", []):
                if cond.get("operator") == "PERCENTAGE_SPLIT":
                    return cond
    return None


def read_controls():
    out = {}
    tuning_state = env_state("room_tuning")
    try:
        tuning = json.loads((tuning_state or {}).get("feature_state_value") or "{}")
    except ValueError:
        tuning = {}
    for key, spec in CONTROLS.items():
        kind = spec["kind"]
        if kind in ("value", "enabled", "event"):
            s = env_state(spec["feature"])
            if s is None:
                continue
            if kind == "value":
                v = s.get("feature_state_value")
                out[key] = int(float(v)) if spec["type"] == "int" and v not in (None, "") else v
            else:
                out[key] = bool(s.get("enabled"))
        elif kind == "tuning":
            out[key] = (tuning.get(spec["room"]) or {}).get(spec["field"], spec["default"])
        elif kind == "rollout":
            seg = segment(spec["segment"])
            cond = _split_condition(seg) if seg else None
            out[key] = int(float(cond["value"])) if cond else None
    return out


def write_control(key, value):
    spec = CONTROLS[key]
    kind = spec["kind"]
    if kind in ("value", "enabled", "event"):
        s = env_state(spec["feature"])
        if s is None:
            return False
        if kind == "value":
            body = {"feature_state_value": value}
        elif kind == "enabled":
            body = {"enabled": bool(value)}
        else:
            body = {"enabled": bool(value), "feature_state_value": json.dumps(EVENT_VALUE)}
        st, _ = admin("PATCH", f"environments/{env_key()}/featurestates/{s['id']}/", body)
        return st in (200, 201)
    if kind == "tuning":
        s = env_state("room_tuning")
        if s is None:
            return False
        try:
            tuning = json.loads(s.get("feature_state_value") or "{}")
        except ValueError:
            tuning = {}
        tuning.setdefault(spec["room"], {})[spec["field"]] = value
        st, _ = admin("PATCH", f"environments/{env_key()}/featurestates/{s['id']}/", {"feature_state_value": json.dumps(tuning)})
        return st in (200, 201)
    if kind == "rollout":
        seg = segment(spec["segment"])
        cond = _split_condition(seg) if seg else None
        if not cond:
            return False
        cond["value"] = str(int(value))
        body = {"name": seg["name"], "description": seg.get("description", ""), "project": seg["project"], "rules": seg["rules"]}
        st, _ = admin("PUT", f"projects/{project_id()}/segments/{seg['id']}/", body)
        return st in (200, 201)
    return False


def validate(key, value):
    """Clamp/convert `value` for control `key`; None if it can't be accepted."""
    spec = CONTROLS.get(key)
    if spec is None:
        return None
    kind = spec["kind"]
    if kind in ("enabled", "event"):
        return value if isinstance(value, bool) else None
    if spec.get("type") == "choice":
        return value if value in spec["choices"] else None
    if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(value):
        return None
    v = min(max(float(value), spec["min"]), spec["max"])
    if kind == "tuning" and spec["field"] == "fire_interval":
        return round(v, 2)
    return int(round(v))


# --- Stats (read-only SQL) ----------------------------------------------------------------------

def sql(query):
    env = dict(os.environ, PGPASSWORD=PG["password"])
    r = subprocess.run(["psql", "-h", PG["host"], "-U", PG["user"], "-d", PG["db"], "-tA", "-F", "\t", "-c", query],
                       capture_output=True, text=True, env=env, timeout=10)
    if r.returncode != 0:
        raise RuntimeError(r.stderr.strip()[:200])
    return [line.split("\t") for line in r.stdout.splitlines() if line]


def _q(text):
    return "'" + text.replace("'", "''") + "'"


def stats():
    k = _q(env_key())
    ev = f"experimentation_sdkexperimentationevent where environment_key={k}"
    one = lambda q: int(float((sql(q) or [["0"]])[0][0] or 0))
    out = {
        "players_total": one(f"select count(distinct identifier) from {ev}"),
        "players_24h": one(f"select count(distinct identifier) from {ev} and timestamp > now() - interval '24 hours'"),
        "online_now": one(f"select count(distinct identifier) from {ev} and timestamp > now() - interval '10 minutes'"),
        "humans_total": one(f"select count(distinct identifier) from {ev} and traits::jsonb->>'cohort' = 'human'"),
        "rooms_cleared": one(f"select count(*) from {ev} and event in ('room_1_complete', 'room_complete')"),
        "runs_finished": one(f"select count(*) from {ev} and event = 'run_complete'"),
        "deaths": one(f"select count(*) from {ev} and event in ('room_1_death', 'death')"),
    }
    out["avg_room_1_s"] = round(float((sql(f"select coalesce(avg(nullif(value,'')::float), 0) from {ev} and event='room_1_time'") or [["0"]])[0][0]), 1)
    # Funnel: distinct players reaching each step.
    steps = [("Saw room 1", "event = '$flag_exposure' and feature_name = 'onboarding_style'"),
             ("Cleared room 1", "event = 'room_1_complete'"),
             ("Cleared room 2", "event = 'room_complete' and value = '2'"),
             ("Cleared room 3", "event = 'room_complete' and value = '3'"),
             ("Cleared room 4", "event = 'room_complete' and value = '4'"),
             ("Finished the run", "event = 'run_complete'")]
    out["funnel"] = [{"step": s, "players": one(f"select count(distinct identifier) from {ev} and {cond}")} for s, cond in steps]
    # Events per minute, last 60 minutes.
    rows = sql(f"select floor(extract(epoch from (now() - timestamp)) / 60)::int as m, count(*) from {ev} "
               f"and timestamp > now() - interval '60 minutes' group by 1")
    per = [0] * 60
    for m, n in rows:
        if 0 <= int(m) < 60:
            per[59 - int(m)] = int(n)
    out["events_per_min"] = per
    out["cohorts"] = [{"name": r[0] or "unknown", "players": int(r[1])} for r in
                      sql(f"select traits::jsonb->>'cohort', count(distinct identifier) from {ev} group by 1 order by 2 desc")]
    out["platforms"] = [{"name": r[0] or "unknown", "players": int(r[1])} for r in
                        sql(f"select traits::jsonb->>'platform', count(distinct identifier) from {ev} group by 1 order by 2 desc limit 6")]
    # Recent player moments for the feed.
    recent = sql(f"select to_char(timestamp at time zone 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"'), identifier, event, coalesce(value,''), "
                 f"coalesce(traits::jsonb->>'cohort','') from {ev} and event in ('room_1_complete','room_complete','run_complete','room_1_death','death','quit_before_room_1') "
                 f"order by timestamp desc limit 18")
    out["moments"] = [{"at": r[0], "who": _who(r[1], r[4]), "event": r[2], "value": r[3]} for r in recent]
    return out


def _who(identifier, cohort):
    tag = hashlib.sha1(identifier.encode()).hexdigest()[:4]
    return ("Bot" if cohort in ("bot", "automated") else "Player") + " #" + tag


def experiment():
    rows = sql("select experiment_id, payload::text, to_char(as_of at time zone 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"') from experimentation_experimentresults "
               "where experiment_id in (2, 3) order by as_of desc")
    out = {}
    for xid, payload, as_of in rows:
        if int(xid) in out:
            continue
        try:
            p = json.loads(payload)
        except ValueError:
            continue
        metrics = p.get("metrics") or []
        if not metrics:
            continue
        m = metrics[0]
        arms = {}
        for name, v in (m.get("variants") or {}).items():
            n = int(v.get("n", 0))
            arms[name] = {"n": n, "rate": (float(v.get("sum", 0)) / n) if n else 0.0}
        inf = next(iter((m.get("inference") or {}).values()), None)
        out[int(xid)] = {"as_of": as_of, "arms": arms, "inference": inf, "guardrails": [
            {"metric_id": g.get("metric_id"), "inference": next(iter((g.get("inference") or {}).values()), None),
             "arms": {a: {"n": int(v.get("n", 0)), "mean": (float(v.get("sum", 0)) / int(v.get("n", 1))) if v.get("n") else 0.0}
                      for a, v in (g.get("variants") or {}).items()}} for g in metrics[1:]]}
    return out


def build_state():
    state = {"generated_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "environment": ENV_NAME}
    try:
        state["stats"] = stats()
    except Exception as e:  # stats are best-effort; the controls still work
        state["stats_error"] = str(e)[:120]
    try:
        state["experiment"] = experiment()
    except Exception as e:
        state["experiment_error"] = str(e)[:120]
    state["controls"] = read_controls()
    state["specs"] = {k: {x: v for x, v in s.items() if x in ("label", "min", "max", "default", "choices", "kind", "type")} for k, s in CONTROLS.items()}
    state["activity"] = list(_activity)
    return state


def cached_state(force=False):
    with _lock:
        if force or _cache["state"] is None or time.time() - _cache["at"] > STATE_TTL:
            _cache["state"] = build_state()
            _cache["at"] = time.time()
        return _cache["state"]


# --- HTTP --------------------------------------------------------------------------------------

def _allowed(client):
    now = time.time()
    q = _writes[client]
    while q and now - q[0] > 60:
        q.popleft()
    total = sum(1 for d in _writes.values() for t in d if now - t <= 60)
    if len(q) >= WRITES_PER_CLIENT_PER_MIN or total >= WRITES_GLOBAL_PER_MIN:
        return False
    q.append(now)
    return True


class Handler(BaseHTTPRequestHandler):
    server_version = "liveops"

    def log_message(self, *args):
        pass

    def _client(self):
        ip = self.headers.get("X-Forwarded-For", self.client_address[0]).split(",")[0].strip()
        return hashlib.sha1(ip.encode()).hexdigest()[:10]

    def _send(self, code, payload):
        body = json.dumps(payload, separators=(",", ":")).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path.split("?")[0] in ("/state", "/state/"):
            self._send(200, cached_state())
        elif self.path == "/health":
            self._send(200, {"ok": True})
        else:
            self._send(404, {"error": "not found"})

    def do_POST(self):
        path = self.path.split("?")[0].rstrip("/")
        length = min(int(self.headers.get("Content-Length") or 0), 4096)
        try:
            body = json.loads(self.rfile.read(length) or b"{}")
        except ValueError:
            return self._send(400, {"error": "bad json"})
        client = self._client()
        if path == "/control":
            key = body.get("key") if isinstance(body, dict) else None
            value = validate(key, body.get("value")) if key in CONTROLS else None
            if value is None:
                return self._send(400, {"error": "unknown control or bad value"})
            if not _allowed(client):
                return self._send(429, {"error": "slow down: too many changes this minute"})
            before = cached_state().get("controls", {}).get(key)
            if not write_control(key, value):
                return self._send(502, {"error": "Flagsmith refused the change"})
            _activity.appendleft({"at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "kind": "control",
                                  "label": CONTROLS[key]["label"], "from": before, "to": value})
            return self._send(200, cached_state(force=True))
        if path == "/reset":
            if not _allowed(client):
                return self._send(429, {"error": "slow down"})
            s = env_state("room_tuning")
            if s:
                admin("PATCH", f"environments/{env_key()}/featurestates/{s['id']}/", {"feature_state_value": json.dumps(DEFAULT_TUNING)})
            for key, spec in CONTROLS.items():
                if spec["kind"] != "tuning":
                    write_control(key, spec["default"])
            _activity.appendleft({"at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "kind": "reset", "label": "Everything back to defaults"})
            return self._send(200, cached_state(force=True))
        return self._send(404, {"error": "not found"})


def refresh_results_forever():
    """Asks Flagsmith to recompute the Track 1 experiments every 10 minutes (it allows one per 5),
    so the dashboard's experiment card stays live as people play."""
    while True:
        for xid in (2, 3):
            try:
                admin("POST", f"environments/{env_key()}/experiments/{xid}/results/refresh/")
            except Exception:
                pass
        time.sleep(600)


if __name__ == "__main__":
    print(f"liveops: listening on :{PORT}, environment {ENV_NAME}", flush=True)
    threading.Thread(target=refresh_results_forever, daemon=True).start()
    ThreadingHTTPServer(("0.0.0.0", PORT), Handler).serve_forever()
