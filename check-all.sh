#!/bin/bash
# Run Harness diagnostics for multiple project directories.

set +e

if [ $# -eq 0 ]; then
  echo "Usage: $0 <project-path> [project-path...]"
  exit 1
fi

PASS=0
FAIL=0
SKIP=0

for project_input in "$@"; do
  if [ ! -d "$project_input" ]; then
    echo "⏭️  $project_input — directory does not exist"
    SKIP=$((SKIP + 1))
    continue
  fi

  project="$(cd "$project_input" && pwd)"
  checker="$project/harness/check.sh"
  if [ ! -f "$checker" ]; then
    echo "⏭️  $project — Harness is not installed"
    SKIP=$((SKIP + 1))
    continue
  fi

  echo "## $project"
  if bash "$checker"; then
    PASS=$((PASS + 1))
  else
    FAIL=$((FAIL + 1))
  fi
  echo ""
done

echo "Summary: $PASS ready, $FAIL failed, $SKIP skipped"
[ "$FAIL" -eq 0 ]
