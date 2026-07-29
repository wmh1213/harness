#!/bin/bash
# List or apply optional Harness profiles.

set -e

TOOLKIT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PROFILES_DIR="$TOOLKIT_DIR/profiles"
COMMAND="${1:-list}"
if [ $# -gt 0 ]; then
  shift
fi

list_profiles() {
  echo "Available profiles:"
  found=0
  for directory in "$PROFILES_DIR"/*; do
    [ -d "$directory" ] || continue
    [ -f "$directory/hooks.conf" ] || continue
    echo "  - ${directory##*/}"
    found=$((found + 1))
  done
  [ "$found" -gt 0 ] || echo "  (none)"
}

apply_profile() {
  local name="${1:-}"
  local project_input="${2:-}"

  if [[ ! "$name" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; then
    echo "Invalid profile name: $name" >&2
    exit 1
  fi
  if [ -z "$project_input" ] || [ ! -d "$project_input" ]; then
    echo "Usage: $0 apply <profile-name> <project-path>" >&2
    exit 1
  fi

  local profile_dir="$PROFILES_DIR/$name"
  local project_root
  project_root="$(cd "$project_input" && pwd)"
  local harness_dir="$project_root/harness"
  local config_file="$project_root/harness.config.json"

  if [ ! -f "$profile_dir/hooks.conf" ]; then
    echo "Profile does not exist: $name" >&2
    exit 1
  fi
  if [ ! -d "$harness_dir" ] || [ ! -f "$config_file" ]; then
    echo "Harness is not installed in $project_root" >&2
    exit 1
  fi

  local hooks_relative="harness/hooks/profile-${name}.conf"
  cp "$profile_dir/hooks.conf" "$project_root/$hooks_relative"
  if [ -d "$profile_dir/tools" ]; then
    cp -R "$profile_dir/tools/." "$harness_dir/tools/"
    chmod +x "$harness_dir/tools/"*.sh
  fi

  python3 - "$config_file" "$hooks_relative" <<'PYEOF'
import json
import sys

path, hooks_path = sys.argv[1:3]
with open(path, encoding="utf-8") as fh:
    data = json.load(fh)
data.setdefault("paths", {})["hooks"] = hooks_path
with open(path, "w", encoding="utf-8") as fh:
    json.dump(data, fh, ensure_ascii=False, indent=2)
    fh.write("\n")
PYEOF

  echo "Applied profile '$name' to $project_root"
  echo "Run: $harness_dir/bin/harness check"
}

case "$COMMAND" in
  list) list_profiles ;;
  apply) apply_profile "$@" ;;
  *)
    echo "Usage: $0 list | apply <profile-name> <project-path>" >&2
    exit 1
    ;;
esac
