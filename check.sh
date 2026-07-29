#!/bin/bash
# Read-only Harness installation diagnostics.

set +e

HARNESS_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$HARNESS_DIR/lib/config.sh"
HOOKS_CONF="$(harness_abs_path "$(harness_config_get "paths.hooks" "harness/hooks/hooks.conf")")"

ERRORS=0
WARNINGS=0

ok() {
  echo "  ✅ $1"
}

warn() {
  echo "  ⚠️  $1"
  WARNINGS=$((WARNINGS + 1))
}

error() {
  echo "  ❌ $1"
  ERRORS=$((ERRORS + 1))
}

echo "# Harness check"
echo "  Harness: $HARNESS_DIR"
echo "  Project: $PROJECT_ROOT"
echo "  Config:  $HARNESS_CONFIG"
echo ""

echo "## 1. Installation"
required_files=(
  "VERSION"
  "bin/harness"
  "lib/config.sh"
  "workflows/state-engine.sh"
  "workflows/state-machine.md"
  "hooks/hooks.conf"
  "hooks/file-guard.sh"
  "context/design-handoff.md"
  "context/code-handoff.md"
  "context/test-plan-handoff.md"
  "context/test-code-handoff.md"
  "context/validation-handoff.md"
)
for relative in "${required_files[@]}"; do
  if [ -f "$HARNESS_DIR/$relative" ]; then
    ok "$relative"
  else
    error "Missing $relative"
  fi
done

echo ""
echo "## 2. Configuration"
if [ ! -f "$HARNESS_CONFIG" ]; then
  error "Missing harness.config.json in project root"
else
  if python3 - "$HARNESS_CONFIG" <<'PYEOF' >/dev/null 2>&1
import json
import sys

with open(sys.argv[1], encoding="utf-8") as fh:
    data = json.load(fh)
assert data.get("schema_version") == 1
assert isinstance(data.get("project", {}).get("name"), str)
assert isinstance(data.get("paths"), dict)
assert isinstance(data.get("commands"), dict)
assert isinstance(data.get("roles"), dict)
PYEOF
  then
    ok "Configuration is valid (schema version 1)"
    ok "Project name: $(harness_config_get "project.name" "unnamed")"
  else
    error "Configuration is invalid or uses an unsupported schema"
  fi
fi

echo ""
echo "## 3. Configured paths"
for key in paths.design paths.test_plans paths.test_reports paths.knowledge; do
  value="$(harness_config_get "$key" "")"
  if [ -z "$value" ]; then
    warn "$key is not configured"
  elif [ -d "$(harness_abs_path "$value")" ]; then
    ok "$key → $value"
  else
    warn "$key does not exist yet → $value"
  fi
done

for key in paths.source_roots paths.test_roots; do
  found=0
  configured=0
  while IFS= read -r value; do
    [ -n "$value" ] || continue
    configured=$((configured + 1))
    if [ -d "$(harness_abs_path "$value")" ]; then
      ok "$key → $value"
      found=$((found + 1))
    else
      warn "$key does not exist → $value"
    fi
  done < <(harness_config_list "$key")
  [ "$configured" -eq 0 ] && warn "$key has no entries"
done

echo ""
echo "## 4. Shell implementation"
syntax_failures=0
while IFS= read -r script; do
  if ! bash -n "$script"; then
    error "Shell syntax error: ${script#"$HARNESS_DIR"/}"
    syntax_failures=$((syntax_failures + 1))
  fi
done < <(find "$HARNESS_DIR" -type f -name "*.sh" | sort)
[ "$syntax_failures" -eq 0 ] && ok "All shell scripts pass bash -n"

hook_failures=0
if [ -f "$HOOKS_CONF" ]; then
  while IFS= read -r line; do
    [[ "$line" =~ ^[[:space:]]*# ]] && continue
    [[ -z "${line// /}" ]] && continue
    read -r stage hook_type tool arguments <<<"$line"
    if [ ! -f "$HARNESS_DIR/tools/$tool" ]; then
      error "Gate $stage references missing tool: $tool"
      hook_failures=$((hook_failures + 1))
    elif [ "$hook_type" != "BLOCKING" ] && [ "$hook_type" != "ADVISORY" ]; then
      error "Gate $stage has invalid type: $hook_type"
      hook_failures=$((hook_failures + 1))
    fi
  done <"$HOOKS_CONF"
  [ "$hook_failures" -eq 0 ] && ok "All configured gate tools exist"
else
  error "Configured hooks file does not exist: $HOOKS_CONF"
fi

echo ""
echo "## 5. Runtime manifests"
task_count=0
invalid_tasks=0
for task_file in "$HARNESS_DIR/runtime/tasks/"*.json; do
  [ -f "$task_file" ] || continue
  task_count=$((task_count + 1))
  if ! python3 -m json.tool "$task_file" >/dev/null 2>&1; then
    error "Invalid task manifest: ${task_file##*/}"
    invalid_tasks=$((invalid_tasks + 1))
  fi
done
if [ "$invalid_tasks" -eq 0 ]; then
  ok "$task_count task manifest(s), all valid"
fi

echo ""
echo "## Result"
echo "  Errors:   $ERRORS"
echo "  Warnings: $WARNINGS"
if [ "$ERRORS" -gt 0 ]; then
  echo "❌ Harness is not ready."
  exit 1
fi
echo "✅ Harness is ready."
