#!/bin/bash
# Check configured architecture roots for forbidden dependency strings.

set -e

HARNESS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
source "$HARNESS_DIR/lib/config.sh"

CHANGED_ONLY=false
CUSTOM_DIR=""
for argument in "$@"; do
  case "$argument" in
    --changed-only) CHANGED_ONLY=true ;;
    *) CUSTOM_DIR="$argument" ;;
  esac
done

DOMAIN_ROOTS=()
if [ -n "$CUSTOM_DIR" ]; then
  DOMAIN_ROOTS+=("$CUSTOM_DIR")
else
  while IFS= read -r item; do
    [ -n "$item" ] && DOMAIN_ROOTS+=("$item")
  done < <(harness_config_list "architecture.domain_roots")
fi

FORBIDDEN_PATTERNS=()
while IFS= read -r item; do
  [ -n "$item" ] && FORBIDDEN_PATTERNS+=("$item")
done < <(harness_config_list "architecture.forbidden_imports")

if [ ${#DOMAIN_ROOTS[@]} -eq 0 ] || [ ${#FORBIDDEN_PATTERNS[@]} -eq 0 ]; then
  echo "# Architecture dependency check"
  echo "No architecture.domain_roots or architecture.forbidden_imports configured."
  echo "✅ Skipped"
  exit 0
fi

CHECK_FILES=()
add_file() {
  local candidate="$1"
  [ -f "$candidate" ] || return 0
  for existing in "${CHECK_FILES[@]}"; do
    [ "$existing" = "$candidate" ] && return 0
  done
  CHECK_FILES+=("$candidate")
}

path_is_in_domain() {
  local candidate="$1"
  local root
  for root in "${DOMAIN_ROOTS[@]}"; do
    root="${root#./}"
    if [[ "$candidate" == "$root"/* || "$candidate" == "$root" ]]; then
      return 0
    fi
  done
  return 1
}

if [ "$CHANGED_ONLY" = true ] && git -C "$PROJECT_ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  while IFS= read -r changed; do
    [ -n "$changed" ] || continue
    if path_is_in_domain "$changed"; then
      add_file "$PROJECT_ROOT/$changed"
    fi
  done < <(
    {
      git -C "$PROJECT_ROOT" diff --name-only HEAD 2>/dev/null
      git -C "$PROJECT_ROOT" diff --cached --name-only 2>/dev/null
      git -C "$PROJECT_ROOT" ls-files --others --exclude-standard 2>/dev/null
    } | sort -u
  )
else
  for root in "${DOMAIN_ROOTS[@]}"; do
    absolute_root="$(harness_abs_path "$root")"
    if [ -d "$absolute_root" ]; then
      while IFS= read -r file; do
        add_file "$file"
      done < <(find "$absolute_root" -type f)
    fi
  done
fi

echo "# Architecture dependency check"
echo "Files: ${#CHECK_FILES[@]}"

if [ ${#CHECK_FILES[@]} -eq 0 ]; then
  echo "✅ No matching files to inspect."
  exit 0
fi

VIOLATIONS=0
for pattern in "${FORBIDDEN_PATTERNS[@]}"; do
  for file in "${CHECK_FILES[@]}"; do
    matches="$(grep -nF "$pattern" "$file" 2>/dev/null || true)"
    if [ -n "$matches" ]; then
      echo "❌ Forbidden dependency '$pattern' in ${file#"$PROJECT_ROOT"/}"
      echo "$matches"
      VIOLATIONS=$((VIOLATIONS + 1))
    fi
  done
done

if [ "$VIOLATIONS" -gt 0 ]; then
  echo "❌ Found ${VIOLATIONS} forbidden dependency match(es)."
  exit 1
fi
echo "✅ Architecture dependency check passed."
