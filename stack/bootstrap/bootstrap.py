#!/usr/bin/env python3
"""Liveforge bootstrap for a fresh self-hosted Flagsmith.

Runs inside the `bootstrap` compose service (python:3.12-alpine, stdlib only).
Safe to re-run: every step is get-or-create.

Steps:
  1. wait for /health
  2. create the first admin (signup API) or log in
  3. organisation "Liveforge Demo", project "Patch Day"
  4. environments Development / Playtest / Production
  5. organisation master API key (persisted, shown only once by Flagsmith)
  6. "Flagsmith database" experimentation warehouse on every environment
  7. seed features (player_speed, boss_speed, dash_enabled, patch_notes_enabled,
     onboarding_style + keyed variant "learn_by_doing")
  8. write .liveforge/credentials.json

Endpoints were checked against Flagsmith main @ 98fa536 (v2.295.x).
"""

from __future__ import annotations

import json
import os
import shutil
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timezone
from typing import Any

FLAGSMITH_URL = os.environ.get("FLAGSMITH_URL", "http://localhost:8000").rstrip("/")
API = FLAGSMITH_URL + "/api/v1/"
ADMIN_EMAIL = os.environ.get("ADMIN_EMAIL", "admin@example.com").strip().lower()
ADMIN_PASSWORD = os.environ.get("ADMIN_PASSWORD", "liveforge-change-me")
DOMAIN = os.environ.get("LIVEFORGE_DOMAIN", "").strip()
HTTPS_PORT = os.environ.get("LIVEFORGE_HTTPS_PORT", "8443").strip() or "8443"
HTTP_PORT = os.environ.get("LIVEFORGE_HTTP_PORT", "8000").strip() or "8000"
EXPECTED_VERSION = os.environ.get("FLAGSMITH_EXPECTED_VERSION", "")
CREDENTIALS_DIR = os.environ.get("LIVEFORGE_CREDENTIALS_DIR", "/liveforge")
CREDENTIALS_FILE = os.path.join(CREDENTIALS_DIR, "credentials.json")
CADDY_ROOT_CERT = os.environ.get(
    "CADDY_ROOT_CERT", "/caddy-data/caddy/pki/authorities/local/root.crt"
)

ORGANISATION_NAME = "Liveforge Demo"
PROJECT_NAME = "Patch Day"
ENVIRONMENT_NAMES = ["Development", "Playtest", "Production"]
MASTER_KEY_NAME = "liveforge-bootstrap"

# initial_value is sent as a string; Flagsmith infers int/bool/string from it.
FEATURES: list[dict[str, Any]] = [
    {
        "name": "player_speed",
        "type": "STANDARD",
        "initial_value": "220",
        "default_enabled": True,
        "description": "Player run speed (px/s). Liveforge demo remote config.",
    },
    {
        "name": "boss_speed",
        "type": "STANDARD",
        "initial_value": "140",
        "default_enabled": True,
        "description": "Boss chase speed (px/s). Liveforge demo remote config.",
    },
    {
        "name": "dash_enabled",
        "type": "STANDARD",
        "initial_value": None,
        "default_enabled": True,
        "description": "Patch Day: enables the player's dash ability.",
    },
    {
        "name": "live_event",
        "type": "STANDARD",
        "initial_value": None,
        "default_enabled": False,
        "description": "Live event content (JSON). Off by default; switched on by the live_event_window segment at each player's local midnight.",
    },
    {
        "name": "patch_notes_enabled",
        "type": "STANDARD",
        "initial_value": None,
        "default_enabled": True,
        "description": "Shows the in-game patch notes panel.",
    },
    {
        "name": "aa_check",
        "type": "MULTIVARIATE",
        "initial_value": "a",
        "default_enabled": True,
        "description": "A/A check for the onboarding experiment: exposed at the same moment, never read by the game (both arms identical).",
        "mv_options": [
            {
                "key": "b",
                "type": "unicode",
                "string_value": "b",
                "default_percentage_allocation": 0,
            }
        ],
    },
    {
        "name": "onboarding_style",
        "type": "MULTIVARIATE",
        "initial_value": "guided",  # the control value
        "default_enabled": True,
        "description": "Onboarding experiment: guided (control) vs learn_by_doing.",
        "mv_options": [
            {
                "key": "learn_by_doing",
                "type": "unicode",
                "string_value": "learn_by_doing",
                "default_percentage_allocation": 0,
            }
        ],
    },
    # --- Rooms after room 1 (demo/patch_day/rooms.gd) ---
    {
        "name": "new_rooms",
        "type": "STANDARD",
        "initial_value": None,
        "default_enabled": False,
        "description": "Staged rollout of rooms 2-4. Off by default; on for the new_rooms_rollout segment (50% of identities) and the testers segment.",
    },
    {
        "name": "room_order",
        "type": "STANDARD",
        "initial_value": json.dumps(["hall", "gallery", "keep", "spire", "dark", "collapse"]),
        "default_enabled": True,
        "description": "JSON list of the rooms after room 1. Reorder them, or remove one as a kill switch (takes effect at the next room).",
    },
    {
        "name": "room_layouts",
        "type": "STANDARD",
        "initial_value": "{}",
        "default_enabled": True,
        "description": 'JSON {"room id": [11 rows of 20 to 80 characters]} replacing a room\'s map live; wider than 20 scrolls (legend in demo/patch_day/level.gd). Invalid layouts are ignored.',
    },
    {
        "name": "room_tuning",
        "type": "STANDARD",
        "initial_value": json.dumps({
            "hall": {"bat_speed": 120, "slime_speed": 62},
            "gallery": {"fire_interval": 2.2, "bolt_speed": 150, "slime_speed": 62},
            "keep": {"warden_speed": 118, "burst_count": 8, "bolt_speed": 150, "slime_speed": 62},
        }),
        "default_enabled": True,
        "description": "JSON enemy tuning per room, applied live with a patch note. Values are clamped to safe ranges in the game.",
    },
    {
        "name": "difficulty",
        "type": "STANDARD",
        "initial_value": "normal",
        "default_enabled": True,
        "description": "normal | hard. The veterans segment (trait runs_completed >= 1) gets hard.",
    },
    {
        "name": "splash_texts",
        "type": "STANDARD",
        "initial_value": "[]",
        "default_enabled": True,
        "description": "JSON list of home-screen splash lines (Minecraft-style). Empty = built-in lines. Lines that mention goals or controls are dropped, to protect the onboarding experiment.",
    },
    {
        "name": "story_enabled",
        "type": "STANDARD",
        "initial_value": None,
        "default_enabled": True,
        "description": "Story slides between rooms (shown once per device). A kill switch, and a ready experiment: does the story raise run completion?",
    },
    {
        "name": "heart_pickups",
        "type": "STANDARD",
        "initial_value": None,
        "default_enabled": True,
        "description": "Heart potions in rooms 2-4. A candidate for a future experiment (do potions raise run completion?).",
    },
]


def _rule(*conditions: dict[str, Any]) -> list[dict[str, Any]]:
    """One ALL rule holding an ANY rule with the given conditions (Flagsmith's segment shape)."""
    return [{"type": "ALL", "rules": [{"type": "ANY", "rules": [], "conditions": list(conditions)}], "conditions": []}]


# Segments beyond the live event, and the overrides they drive in every environment.
SEGMENTS: list[dict[str, Any]] = [
    {
        "name": "new_rooms_rollout",
        "description": "Staged rollout of rooms 2-4: 50% of identities by a stable hash. Widen it here.",
        "rules": _rule({"property": "$.identity.key", "operator": "PERCENTAGE_SPLIT", "value": "50"}),
    },
    {
        "name": "testers",
        "description": "The team's own runs: debug builds (cohort=dev) and editor previews (cohort=preview).",
        "rules": _rule({"property": "cohort", "operator": "IN", "value": "dev,preview"}),
    },
    {
        "name": "veterans",
        "description": "Players who finished at least one full run (trait runs_completed >= 1).",
        "rules": _rule({"property": "runs_completed", "operator": "GREATER_THAN_INCLUSIVE", "value": "1"}),
    },
]
OVERRIDES: list[dict[str, Any]] = [
    {"feature": "new_rooms", "segment": "testers", "enabled": True, "value": None},
    {"feature": "new_rooms", "segment": "new_rooms_rollout", "enabled": True, "value": None},
    {"feature": "difficulty", "segment": "veterans", "enabled": True, "value": "hard"},
]


# --------------------------------------------------------------------------- output


def say(label: str, result: str) -> None:
    print(f"[liveforge] {label:<40} {result}", flush=True)


def fail(message: str) -> None:
    print(f"[liveforge] ERROR: {message}", file=sys.stderr, flush=True)
    sys.exit(1)


def mask(secret: str | None) -> str:
    if not secret:
        return "(none)"
    return "*" * 8 + secret[-4:]


# --------------------------------------------------------------------------- http


class ApiError(Exception):
    def __init__(self, method: str, url: str, status: int, body: Any) -> None:
        self.status = status
        self.body = body
        super().__init__(f"{method} {url} -> HTTP {status}: {str(body)[:500]}")


def http(
    method: str,
    path: str,
    body: Any = None,
    auth: str | None = None,
    timeout: float = 30,
    retries: int = 5,
) -> tuple[int, Any]:
    """Send a request; return (status, parsed body).

    Retries network errors, 429 and 502-504 (plus 500 for GETs)."""
    url = path if path.startswith("http") else API + path.lstrip("/")
    data = json.dumps(body).encode("utf-8") if body is not None else None
    attempt = 0
    while True:
        attempt += 1
        req = urllib.request.Request(url, data=data, method=method)
        req.add_header("Accept", "application/json")
        req.add_header("User-Agent", "liveforge-bootstrap/1.0")
        if data is not None:
            req.add_header("Content-Type", "application/json; charset=utf-8")
        if auth:
            req.add_header("Authorization", auth)
        try:
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                status, raw = resp.status, resp.read()
        except urllib.error.HTTPError as err:
            status, raw = err.code, err.read()
        except (urllib.error.URLError, TimeoutError, ConnectionError, OSError) as err:
            if attempt >= retries:
                raise ApiError(method, url, 0, f"network error: {err}") from err
            time.sleep(min(2**attempt, 15))
            continue
        retryable = (429, 502, 503, 504) + ((500,) if method == "GET" else ())
        if status in retryable and attempt < retries:
            # e.g. a dropped DB connection right after a dependency restarted
            time.sleep(min(5 * attempt, 30))
            continue
        try:
            parsed = json.loads(raw) if raw else None
        except ValueError:
            parsed = raw.decode("utf-8", "replace")
        return status, parsed


def call(method: str, path: str, body: Any = None, auth: str | None = None) -> Any:
    status, parsed = http(method, path, body, auth)
    if status not in (200, 201, 202, 204):
        raise ApiError(method, path, status, parsed)
    return parsed


def list_all(path: str, auth: str) -> list[dict[str, Any]]:
    """GET a list endpoint, following DRF pagination when present."""
    items: list[dict[str, Any]] = []
    url: str | None = path
    while url:
        data = call("GET", url, auth=auth)
        if isinstance(data, list):
            items.extend(data)
            break
        items.extend(data.get("results", []))
        url = data.get("next")
    return items


# --------------------------------------------------------------------------- credentials


def load_credentials() -> dict[str, Any]:
    try:
        with open(CREDENTIALS_FILE, encoding="utf-8") as fh:
            data = json.load(fh)
            return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def save_credentials(data: dict[str, Any]) -> None:
    os.makedirs(CREDENTIALS_DIR, exist_ok=True)
    tmp = CREDENTIALS_FILE + ".tmp"
    with open(tmp, "w", encoding="utf-8", newline="\n") as fh:
        json.dump(data, fh, indent=2)
        fh.write("\n")
    os.replace(tmp, CREDENTIALS_FILE)
    _fix_ownership(CREDENTIALS_FILE, 0o600)


def _fix_ownership(path: str, mode: int) -> None:
    """On Linux hosts the container runs as root: hand files back to the repo owner."""
    try:
        os.chmod(path, mode)
        owner = os.stat("/bootstrap")
        if os.geteuid() == 0 and owner.st_uid != 0:
            os.chown(path, owner.st_uid, owner.st_gid)
            os.chown(CREDENTIALS_DIR, owner.st_uid, owner.st_gid)
    except (OSError, AttributeError):
        pass  # Docker Desktop bind mounts may not support chmod/chown; harmless.


# --------------------------------------------------------------------------- steps


def wait_for_health(timeout_s: int = 600) -> None:
    deadline = time.time() + timeout_s
    while True:
        try:
            status, _ = http("GET", FLAGSMITH_URL + "/health", timeout=10, retries=1)
            if status == 200:
                say("Flagsmith /health", "ok")
                return
        except ApiError:
            pass
        if time.time() > deadline:
            fail(f"Flagsmith at {FLAGSMITH_URL} was not healthy after {timeout_s}s")
        time.sleep(3)


def flagsmith_version() -> str:
    status, data = http("GET", FLAGSMITH_URL + "/version/")
    version = ""
    if status == 200 and isinstance(data, dict):
        version = str(data.get("image_tag") or data.get("version") or "")
    if not version or version == "unknown":
        version = EXPECTED_VERSION or "unknown"
    return version


def login() -> str | None:
    status, data = http(
        "POST", "auth/login/", {"email": ADMIN_EMAIL, "password": ADMIN_PASSWORD}
    )
    if status == 200 and isinstance(data, dict):
        if data.get("key"):
            return f"Token {data['key']}"
        if data.get("ephemeral_token"):
            fail(f"{ADMIN_EMAIL} has MFA enabled; the bootstrap cannot log in as it.")
    if status in (400, 401, 403):
        return None
    raise ApiError("POST", "auth/login/", status, data)


def ensure_admin() -> str:
    if len(ADMIN_PASSWORD) < 8:
        fail("ADMIN_PASSWORD must be at least 8 characters.")
    token = login()
    if token:
        say("admin user", f"exists ({ADMIN_EMAIL})")
        return token

    body: dict[str, Any] = {
        "email": ADMIN_EMAIL,
        "password": ADMIN_PASSWORD,
        "first_name": "Liveforge",
        "last_name": "Admin",
        "sign_up_type": "NO_INVITE",
        "superuser": True,  # only honoured while no other user exists
    }
    status, data = http("POST", "auth/users/", body)
    if status == 400 and isinstance(data, dict) and "superuser" in data:
        body.pop("superuser")
        status, data = http("POST", "auth/users/", body)
        superuser = False
    else:
        superuser = True
    if status == 400 and isinstance(data, dict) and "email" in data:
        fail(
            f"user {ADMIN_EMAIL} already exists but ADMIN_PASSWORD does not match. "
            "Use the current password in .env, or wipe the stack with `docker compose down -v`."
        )
    if status == 403:
        fail("signup is disabled (PREVENT_SIGNUP=true) and the admin does not exist yet.")
    if status not in (200, 201):
        raise ApiError("POST", "auth/users/", status, data)

    token = login()
    if not token and isinstance(data, dict) and data.get("key"):
        token = f"Token {data['key']}"
    if not token:
        fail("admin was created but logging in failed")
    say("admin user", f"created ({ADMIN_EMAIL}{', superuser' if superuser else ''})")
    return token


def ensure_organisation(auth: str) -> dict[str, Any]:
    for org in list_all("organisations/", auth):
        if org.get("name") == ORGANISATION_NAME:
            say(f'organisation "{ORGANISATION_NAME}"', f"exists (id {org['id']})")
            return org
    org = call("POST", "organisations/", {"name": ORGANISATION_NAME}, auth)
    say(f'organisation "{ORGANISATION_NAME}"', f"created (id {org['id']})")
    return org


def ensure_project(auth: str, organisation_id: int) -> dict[str, Any]:
    for project in list_all(f"projects/?organisation={organisation_id}", auth):
        if project.get("name") == PROJECT_NAME:
            say(f'project "{PROJECT_NAME}"', f"exists (id {project['id']})")
            return project
    project = call(
        "POST",
        "projects/",
        {"name": PROJECT_NAME, "organisation": organisation_id},
        auth,
    )
    say(f'project "{PROJECT_NAME}"', f"created (id {project['id']})")
    return project


def ensure_environments(auth: str, project_id: int) -> dict[str, dict[str, Any]]:
    # Creating a project over the API does not create environments; the
    # dashboard's "new project" flow does that client-side. So create them here.
    existing = {
        env["name"]: env for env in list_all(f"environments/?project={project_id}", auth)
    }
    result: dict[str, dict[str, Any]] = {}
    for name in ENVIRONMENT_NAMES:
        env = existing.get(name)
        if env:
            say(f'environment "{name}"', f"exists (id {env['id']})")
        else:
            env = call("POST", "environments/", {"name": name, "project": project_id}, auth)
            say(f'environment "{name}"', f"created (id {env['id']})")
        result[name] = env
    return result


def ensure_master_key(
    auth: str, organisation_id: int, project_id: int, previous: dict[str, Any]
) -> tuple[str, str]:
    key = previous.get("master_api_key")
    if key and previous.get("organisation_id") == organisation_id:
        status, _ = http("GET", f"projects/{project_id}/", auth=f"Api-Key {key}")
        if status == 200:
            say("organisation master API key", f"exists ({mask(key)})")
            return key, str(previous.get("master_api_key_prefix") or "")

    # Flagsmith only shows a key once. Any earlier bootstrap-managed key we no
    # longer hold is unrecoverable, so revoke it and mint a fresh one.
    base = f"organisations/{organisation_id}/master-api-keys/"
    for stale in list_all(base, auth):
        if stale.get("name") == MASTER_KEY_NAME and stale.get("prefix"):
            http("DELETE", f"{base}{stale['prefix']}/", auth=auth)
    created = call("POST", base, {"name": MASTER_KEY_NAME, "is_admin": True}, auth)
    key = created.get("key")
    if not key:
        fail("Flagsmith did not return the new master API key")
    say("organisation master API key", f"created ({mask(key)})")
    return key, str(created.get("prefix") or "")


def _is_flagsmith_database(config: Any) -> bool:
    return isinstance(config, dict) and config.get("source") == "flagsmith_database"


def ensure_warehouse(auth: str, env: dict[str, Any]) -> str:
    key = env["api_key"]
    label = f'warehouse "{env["name"]}"'
    path = f"environments/{key}/warehouse-connections/"
    connections = list_all(path, auth)
    if any(_is_flagsmith_database(c.get("config")) for c in connections):
        say(label, "Flagsmith database already enabled")
        return "enabled"
    if connections:
        kind = connections[0].get("warehouse_type")
        say(label, f"WARNING: environment already uses a '{kind}' warehouse; left unchanged")
        return f"other:{kind}"
    status, data = http(
        "POST",
        path,
        {"warehouse_type": "postgres", "config": {"source": "flagsmith_database"}},
        auth,
    )
    if status == 409:
        say(label, "Flagsmith database already enabled")
        return "enabled"
    if status not in (200, 201):
        raise ApiError("POST", path, status, data)
    say(label, f"Flagsmith database enabled (status {data.get('status')})")
    return "enabled"


def ensure_features(auth: str, project_id: int) -> dict[str, int]:
    base = f"projects/{project_id}/features/"
    existing = {f["name"]: f for f in list_all(base, auth)}
    ids: dict[str, int] = {}
    for spec in FEATURES:
        name = spec["name"]
        feature = existing.get(name)
        if feature:
            note = ""
            if feature.get("type") != spec["type"]:
                note = f" (WARNING: type is {feature.get('type')}, expected {spec['type']})"
            say(f"feature {name}", f"exists (id {feature['id']}){note}")
        else:
            body = {k: spec[k] for k in ("name", "type", "default_enabled", "description")}
            if spec["initial_value"] is not None:
                body["initial_value"] = spec["initial_value"]
            feature = call("POST", base, body, auth)
            value = spec["initial_value"]
            detail = f"value {value}, " if value is not None else ""
            enabled = "enabled" if spec["default_enabled"] else "disabled"
            say(f"feature {name}", f"created (id {feature['id']}, {detail}{enabled})")
        ids[name] = feature["id"]
        for option in spec.get("mv_options", []):
            ensure_mv_option(auth, project_id, feature["id"], option)
    return ids


def ensure_mv_option(
    auth: str, project_id: int, feature_id: int, option: dict[str, Any]
) -> None:
    # The variant `key` is only writable through this dedicated endpoint
    # (the nested serializer on the feature marks it read-only).
    base = f"projects/{project_id}/features/{feature_id}/mv-options/"
    label = f"  variant {option['key']}"
    options = list_all(base, auth)
    for existing in options:
        if existing.get("key") == option["key"]:
            say(label, f"exists (option id {existing['id']})")
            return
    body = {"feature": feature_id, **option}
    for existing in options:
        if existing.get("key") is None and existing.get("string_value") == option["string_value"]:
            # Option created without a key (e.g. in an older dashboard): add the key.
            body["default_percentage_allocation"] = existing.get(
                "default_percentage_allocation", option["default_percentage_allocation"]
            )
            updated = call("PUT", f"{base}{existing['id']}/", body, auth)
            say(label, f"key added (option id {updated['id']})")
            return
    created = call("POST", base, body, auth)
    say(
        label,
        f"created (option id {created['id']}, {option['default_percentage_allocation']}% default)",
    )


# --------------------------------------------------------------------------- live event

# A live event switches on at each player's LOCAL midnight with no scheduler: the Godot runtime
# sends a `local_day` trait (days since 1970-01-01 in the player's time zone) and this segment
# matches a range of days. Configure with LIVEFORGE_EVENT_START / LIVEFORGE_EVENT_END (YYYY-MM-DD).
EVENT_FEATURE = "live_event"
EVENT_SEGMENT = "live_event_window"
EVENT_START = os.environ.get("LIVEFORGE_EVENT_START", "2026-11-28")
EVENT_END = os.environ.get("LIVEFORGE_EVENT_END", "2026-11-29")
EVENT_VALUE = os.environ.get(
    "LIVEFORGE_EVENT_VALUE",
    json.dumps({"title": "Toggle Wars Weekend", "banner": "Double crystals all weekend!", "crystal_multiplier": 2}),
)


def local_day(iso_date: str) -> int:
    return (datetime.strptime(iso_date, "%Y-%m-%d").date() - datetime(1970, 1, 1).date()).days


def ensure_event_segment(auth: str, project_id: int) -> int:
    base = f"projects/{project_id}/segments/"
    for seg in list_all(base, auth):
        if seg.get("name") == EVENT_SEGMENT:
            say(f"segment {EVENT_SEGMENT}", f"exists (id {seg['id']}; edit its days in the dashboard)")
            return int(seg["id"])
    start, end = local_day(EVENT_START), local_day(EVENT_END)
    body = {
        "name": EVENT_SEGMENT,
        "project": project_id,
        "description": f"Live event window {EVENT_START}..{EVENT_END} in each player's local time (trait local_day).",
        "rules": [{
            "type": "ALL",
            "rules": [
                {"type": "ANY", "conditions": [{"property": "local_day", "operator": "GREATER_THAN_INCLUSIVE", "value": str(start)}]},
                {"type": "ANY", "conditions": [{"property": "local_day", "operator": "LESS_THAN_INCLUSIVE", "value": str(end)}]},
            ],
            "conditions": [],
        }],
    }
    seg = call("POST", base, body, auth)
    say(f"segment {EVENT_SEGMENT}", f"created (id {seg['id']}, local_day {start}..{end})")
    return int(seg["id"])


def ensure_event_override(auth: str, env: dict[str, Any], feature_id: int, segment_id: int) -> None:
    label = f'  event override "{env["name"]}"'
    existing = list_all(f"features/feature-segments/?environment={env['id']}&feature={feature_id}", auth)
    if any(int(fs.get("segment", -1)) == segment_id for fs in existing):
        say(label, "exists")
        return
    body = {
        "enabled": True,
        "feature_state_value": {"type": "unicode", "string_value": EVENT_VALUE},
        "feature_segment": {"segment": segment_id},
    }
    call("POST", f"environments/{env['api_key']}/features/{feature_id}/create-segment-override/", body, auth)
    say(label, "created (on for players inside the window)")


def ensure_segments(auth: str, project_id: int) -> dict[str, int]:
    base = f"projects/{project_id}/segments/"
    existing = {seg.get("name"): int(seg["id"]) for seg in list_all(base, auth)}
    ids: dict[str, int] = {}
    for spec in SEGMENTS:
        name = spec["name"]
        if name in existing:
            say(f"segment {name}", f"exists (id {existing[name]}; edit it in the dashboard)")
            ids[name] = existing[name]
            continue
        seg = call("POST", base, {"project": project_id, **spec}, auth)
        say(f"segment {name}", f"created (id {seg['id']})")
        ids[name] = int(seg["id"])
    return ids


def ensure_override(
    auth: str, env: dict[str, Any], feature_id: int, segment_id: int, spec: dict[str, Any]
) -> None:
    label = f'  override {spec["feature"]} <- {spec["segment"]} "{env["name"]}"'
    existing = list_all(f"features/feature-segments/?environment={env['id']}&feature={feature_id}", auth)
    if any(int(fs.get("segment", -1)) == segment_id for fs in existing):
        say(label, "exists")
        return
    value = spec["value"]
    body = {
        "enabled": spec["enabled"],
        # A flag without a value still needs a value object; an empty string reads as "no value".
        "feature_state_value": {"type": "unicode", "string_value": "" if value is None else str(value)},
        "feature_segment": {"segment": segment_id},
    }
    call("POST", f"environments/{env['api_key']}/features/{feature_id}/create-segment-override/", body, auth)
    say(label, "created" + ("" if value is None else f" (value {value})"))


def copy_caddy_root_cert() -> str | None:
    if DOMAIN:
        return None  # public mode uses Let's Encrypt
    deadline = time.time() + 30
    while not os.path.exists(CADDY_ROOT_CERT) and time.time() < deadline:
        time.sleep(1)
    if not os.path.exists(CADDY_ROOT_CERT):
        say("Caddy local CA certificate", "not found yet (re-run bootstrap later)")
        return None
    target = os.path.join(CREDENTIALS_DIR, "caddy-root.crt")
    shutil.copyfile(CADDY_ROOT_CERT, target)
    _fix_ownership(target, 0o644)
    say("Caddy local CA certificate", "copied to .liveforge/caddy-root.crt")
    return ".liveforge/caddy-root.crt"


def self_check(env: dict[str, Any]) -> None:
    req = urllib.request.Request(API + "flags/", headers={"X-Environment-Key": env["api_key"]})
    try:
        with urllib.request.urlopen(req, timeout=15) as resp:
            names = sorted(f["feature"]["name"] for f in json.loads(resp.read()))
        say(f'SDK flags check "{env["name"]}"', f"{len(names)} flags: {', '.join(names)}")
    except (urllib.error.URLError, ValueError, KeyError, TypeError) as err:
        say(f'SDK flags check "{env["name"]}"', f"WARNING: {err}")


# --------------------------------------------------------------------------- main


def public_base_url() -> str:
    if DOMAIN:
        port = "" if HTTPS_PORT == "443" else f":{HTTPS_PORT}"
        return f"https://{DOMAIN}{port}"
    return f"https://localhost:{HTTPS_PORT}"


def main() -> None:
    say("Flagsmith", FLAGSMITH_URL)
    wait_for_health()
    version = flagsmith_version()
    note = ""
    if EXPECTED_VERSION and version not in (EXPECTED_VERSION, f"v{EXPECTED_VERSION}"):
        note = f" (WARNING: expected {EXPECTED_VERSION})"
    say("Flagsmith version", version + note)

    previous = load_credentials()
    auth = ensure_admin()
    organisation = ensure_organisation(auth)
    project = ensure_project(auth, organisation["id"])
    environments = ensure_environments(auth, project["id"])

    public = public_base_url()
    credentials: dict[str, Any] = {
        "api_url": f"{public}/api/v1/",
        # 127.0.0.1, not localhost: Godot (and some OSes) resolve localhost to ::1 first, while
        # Docker publishes the port on IPv4 only, which makes requests hang until they time out.
        "api_url_internal": f"http://127.0.0.1:{HTTP_PORT}/api/v1/",
        "dashboard_url": f"{public}/",
        "dashboard_url_internal": f"http://localhost:{HTTP_PORT}/",
        "admin_email": ADMIN_EMAIL,
        "organisation_id": organisation["id"],
        "organisation_name": organisation["name"],
        "project_id": project["id"],
        "project_name": project["name"],
        "environments": {
            name: {"id": env["id"], "client_key": env["api_key"]}
            for name, env in environments.items()
        },
        "master_api_key": None,
        "master_api_key_prefix": None,
        "flagsmith_version": version,
        "caddy_root_cert": None,
        "generated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    }

    key, prefix = ensure_master_key(auth, organisation["id"], project["id"], previous)
    credentials["master_api_key"] = key
    credentials["master_api_key_prefix"] = prefix
    save_credentials(credentials)  # persist the key before anything else can fail

    for env in environments.values():
        ensure_warehouse(auth, env)
    feature_ids = ensure_features(auth, project["id"])
    segment_id = ensure_event_segment(auth, project["id"])
    for env in environments.values():
        ensure_event_override(auth, env, feature_ids[EVENT_FEATURE], segment_id)
    segment_ids = ensure_segments(auth, project["id"])
    for env in environments.values():
        for spec in OVERRIDES:
            ensure_override(auth, env, feature_ids[spec["feature"]], segment_ids[spec["segment"]], spec)
    credentials["caddy_root_cert"] = copy_caddy_root_cert()
    save_credentials(credentials)
    self_check(environments["Development"])

    print("", flush=True)
    print("[liveforge] ===== bootstrap complete =====", flush=True)
    print(f"[liveforge] dashboard     {credentials['dashboard_url']}  (or {credentials['dashboard_url_internal']})", flush=True)
    print(f"[liveforge] login         {ADMIN_EMAIL} / password from ADMIN_PASSWORD", flush=True)
    print(f"[liveforge] api_url       {credentials['api_url']}", flush=True)
    for name, env in credentials["environments"].items():
        print(f"[liveforge] {name:<13} client key {env['client_key']}", flush=True)
    print(f"[liveforge] master key    {mask(key)}  (editor only, never ship it)", flush=True)
    print("[liveforge] credentials   stack/.liveforge/credentials.json", flush=True)


if __name__ == "__main__":
    try:
        main()
    except ApiError as err:
        fail(str(err))
    except KeyboardInterrupt:
        fail("interrupted")
