#!/usr/bin/env bash
# Local CI check: Godot import, GUT tests (headless), Python syntax check.
#
# Godot is located in this order:
#   1. $GODOT (path to a Godot 4.7.x executable)
#   2. godot / godot4 on PATH
#   3. the newest Godot_v4* binary under <repo>/.tools/godot or <repo>/../.tools/godot
# Exits non-zero if any step fails.
#
# Usage: tools/check.sh
set -uo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo" || exit 1

find_godot() {
  if [[ -n "${GODOT:-}" ]]; then
    [[ -x "$GODOT" ]] || { echo "GODOT is set to '$GODOT' but it is not an executable file." >&2; return 1; }
    echo "$GODOT"; return 0
  fi
  local name
  for name in godot godot4; do
    if command -v "$name" >/dev/null 2>&1; then command -v "$name"; return 0; fi
  done
  local root found
  for root in "$repo/.tools/godot" "$repo/../.tools/godot"; do
    [[ -d "$root" ]] || continue
    found="$(find "$root" -type f \( -name 'Godot_v4*_linux.x86_64' -o -name 'Godot_v4*_linux.arm64' \
      -o -name 'Godot_v4*_console.exe' -o -path '*Godot.app/Contents/MacOS/Godot' \) 2>/dev/null | sort -r | head -n 1)"
    if [[ -n "$found" ]]; then echo "$found"; return 0; fi
  done
  echo "Godot not found. Set GODOT, put godot on PATH, or unzip Godot 4.7.2 into ../.tools/godot/." >&2
  return 1
}

failures=()
step() {
  local name="$1"; shift
  echo
  echo "==> $name"
  "$@"
  local rc=$?
  if ((rc == 0)); then
    echo "ok: $name"
    return 0
  fi
  echo "FAIL: $name (exit $rc)"
  failures+=("$name")
  return 1
}

[[ -f "$repo/project.godot" ]] || { echo "No project.godot in $repo" >&2; exit 1; }

godot="$(find_godot)" || exit 1
echo "Godot: $godot"
"$godot" --version || { echo "Could not run '$godot --version'" >&2; exit 1; }

if step "Godot import" "$godot" --headless --path "$repo" --import; then
  # --import exits 0 even with broken scripts, and --check-only can't see autoloads, so a
  # headless project scene compiles every project script (see test/parse_check/).
  step "GDScript parse check" "$godot" --headless --path "$repo" res://test/parse_check/parse_check.tscn
  step "GUT tests" "$godot" --headless --path "$repo" -s addons/gut/gut_cmdln.gd \
    -gdir=res://test -ginclude_subdirs -gexit
else
  echo "Skipping GUT tests because import failed."
  failures+=("GUT tests (skipped)")
fi

# Python syntax check (bytecode goes to a temp dir, not __pycache__ in the repo).
py_dirs=()
for d in stack tools bots skills experiments liveops; do [[ -d "$d" ]] && py_dirs+=("$d"); done
py_files=()
if ((${#py_dirs[@]})); then
  while IFS= read -r -d '' f; do py_files+=("$f"); done \
    < <(find "${py_dirs[@]}" -type f -name '*.py' -not -path '*/__pycache__/*' -print0)
fi
if ((${#py_files[@]})); then
  python=""
  for name in python3 python; do
    if command -v "$name" >/dev/null 2>&1; then python="$name"; break; fi
  done
  if [[ -z "$python" ]]; then
    echo "FAIL: Python files found but no python interpreter on PATH."
    failures+=("Python syntax")
  else
    prefix="${TMPDIR:-/tmp}/liveforge-pycache"
    step "Python syntax (${#py_files[@]} files)" "$python" -I -X "pycache_prefix=$prefix" -m py_compile "${py_files[@]}"
    step "Agent Skill tests" "$python" -X "pycache_prefix=$prefix" -m unittest discover -s test/skills
  fi
else
  echo
  echo "==> Python syntax: no .py files under stack/, tools/, bots/, skills/, experiments/ (skipped)"
fi

echo
if ((${#failures[@]})); then
  echo "CHECK FAILED: ${failures[*]}"
  exit 1
fi
echo "CHECK PASSED"
