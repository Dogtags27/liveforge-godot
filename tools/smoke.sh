#!/usr/bin/env bash
# End-to-end smoke test (bash): headless Liveforge runtime against the running self-hosted stack.
# Fetches flags for a fresh identity, sends one event, waits for a 202. Non-zero exit on failure.
#   tools/smoke.sh [Development|Playtest|Production]
set -euo pipefail
repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
env_name="${1:-Development}"
creds="$repo/stack/.liveforge/credentials.json"
[ -f "$creds" ] || { echo "No $creds. Start the stack: cd stack && docker compose up -d" >&2; exit 1; }
command -v jq >/dev/null || { echo "jq is required" >&2; exit 1; }
key="$(jq -r --arg e "$env_name" '.environments[$e].client_key' "$creds")"
api="$(jq -r '.api_url_internal' "$creds")"
godot="${GODOT:-$(command -v godot || command -v godot4 || true)}"
[ -n "$godot" ] || { echo "Godot not found; set GODOT" >&2; exit 1; }
identity="smoke-$(head -c 6 /dev/urandom | od -An -tx1 | tr -d ' \n')"
"$godot" --headless --path "$repo" res://demo/smoke/smoke.tscn -- \
  "--liveforge-api-url=$api" "--liveforge-env-key=$key" "--liveforge-identity=$identity" \
  "--liveforge-trait=cohort=smoke" --liveforge-no-cache
