#!/bin/bash
# Validate project file writes against role paths in harness.config.json.

set -e

HARNESS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
source "$HARNESS_DIR/lib/config.sh"

ROLE="${1:-}"
if [ $# -gt 0 ]; then
  shift
fi

if [ -z "$ROLE" ] || [ $# -eq 0 ]; then
  echo "Usage: $0 <role> <file-path> [file-path...]"
  echo "Roles: PM ARCHITECT DEVELOPER TEST_DESIGNER TEST_EXECUTOR TEST_VALIDATOR"
  exit 1
fi

ALLOWED_PATTERNS=()
while IFS= read -r pattern; do
  [ -n "$pattern" ] && ALLOWED_PATTERNS+=("${pattern#./}")
done < <(harness_config_role_paths "$ROLE")

normalize_path() {
  local input="$1"
  case "$input" in
    "$PROJECT_ROOT"/*) printf '%s\n' "${input#"$PROJECT_ROOT"/}" ;;
    /*) printf '%s\n' "__OUTSIDE_PROJECT__${input}" ;;
    *) printf '%s\n' "${input#./}" ;;
  esac
}

PASS=0
FAIL=0
for requested_path in "$@"; do
  normalized="$(normalize_path "$requested_path")"
  allowed=false

  for pattern in "${ALLOWED_PATTERNS[@]}"; do
    if [[ "$normalized" == $pattern* ]]; then
      allowed=true
      break
    fi
  done

  if [ "$allowed" = true ]; then
    echo "✅ $requested_path"
    PASS=$((PASS + 1))
  else
    echo "❌ $requested_path"
    if [[ "$normalized" == __OUTSIDE_PROJECT__* ]]; then
      echo "   Path is outside the configured project root."
    elif [ ${#ALLOWED_PATTERNS[@]} -eq 0 ]; then
      echo "   Role $ROLE has no writable paths."
    else
      echo "   Allowed prefixes for $ROLE: ${ALLOWED_PATTERNS[*]}"
    fi
    FAIL=$((FAIL + 1))
  fi
done

TOTAL=$((PASS + FAIL))
echo "Result: ${PASS}/${TOTAL} allowed"
[ "$FAIL" -eq 0 ]
