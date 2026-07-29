#!/bin/bash
# Shared project configuration loader for Harness scripts.

if [ -z "${HARNESS_DIR:-}" ]; then
  HARNESS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fi

if [ -n "${HARNESS_PROJECT_ROOT:-}" ]; then
  PROJECT_ROOT="$(cd "$HARNESS_PROJECT_ROOT" && pwd)"
elif [ -f "${HARNESS_DIR}/harness.config.json" ]; then
  # Toolkit source checkout: the Harness directory is also the project root.
  PROJECT_ROOT="$HARNESS_DIR"
else
  PROJECT_ROOT="$(cd "${HARNESS_DIR}/.." && pwd)"
fi

HARNESS_CONFIG="${HARNESS_CONFIG:-${PROJECT_ROOT}/harness.config.json}"

harness_has_config() {
  [ -f "$HARNESS_CONFIG" ]
}

harness_config_get() {
  local key="$1"
  local default_value="${2:-}"

  if [ ! -f "$HARNESS_CONFIG" ] || ! command -v python3 >/dev/null 2>&1; then
    printf '%s\n' "$default_value"
    return 0
  fi

  python3 - "$HARNESS_CONFIG" "$key" "$default_value" <<'PYEOF'
import json
import sys

path, dotted_key, default = sys.argv[1:4]
try:
    with open(path, encoding="utf-8") as fh:
        value = json.load(fh)
    for part in dotted_key.split("."):
        value = value[part]
except (OSError, ValueError, KeyError, TypeError):
    value = default

if isinstance(value, bool):
    print("true" if value else "false")
elif isinstance(value, (dict, list)):
    print(json.dumps(value, ensure_ascii=False))
elif value is None:
    print("")
else:
    print(value)
PYEOF
}

harness_config_list() {
  local key="$1"

  if [ ! -f "$HARNESS_CONFIG" ] || ! command -v python3 >/dev/null 2>&1; then
    return 0
  fi

  python3 - "$HARNESS_CONFIG" "$key" <<'PYEOF'
import json
import sys

path, dotted_key = sys.argv[1:3]
try:
    with open(path, encoding="utf-8") as fh:
        value = json.load(fh)
    for part in dotted_key.split("."):
        value = value[part]
except (OSError, ValueError, KeyError, TypeError):
    value = []

if not isinstance(value, list):
    value = []
for item in value:
    if isinstance(item, (str, int, float)):
        print(item)
PYEOF
}

harness_config_role_paths() {
  harness_config_list "roles.$1"
}

harness_abs_path() {
  local value="$1"
  case "$value" in
    /*) printf '%s\n' "$value" ;;
    *) printf '%s/%s\n' "$PROJECT_ROOT" "$value" ;;
  esac
}

export HARNESS_DIR PROJECT_ROOT HARNESS_CONFIG
