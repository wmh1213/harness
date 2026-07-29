#!/bin/bash
# Check that every numeric rule boundary is covered on both sides.

set -e

HARNESS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
source "$HARNESS_DIR/lib/config.sh"

MODULE="${1:-}"
if [ -z "$MODULE" ]; then
  echo "Usage: $0 <module>"
  exit 1
fi

PLAN_ROOT="$(harness_config_get "paths.test_plans" "harness/test-plans")"
KNOWLEDGE_ROOT="$(harness_config_get "paths.knowledge" "harness/knowledge")"
PLAN_FILE="$(harness_abs_path "${PLAN_ROOT}/${MODULE}-test-plan.md")"
KNOWLEDGE_DIR="$(harness_abs_path "${KNOWLEDGE_ROOT}/domain")"

if [ ! -f "$PLAN_FILE" ]; then
  echo "Test plan does not exist: ${PLAN_ROOT}/${MODULE}-test-plan.md"
  exit 1
fi

python3 - "$PLAN_FILE" "$KNOWLEDGE_DIR" "$MODULE" <<'PYEOF'
from pathlib import Path
import re
import sys

plan_path = Path(sys.argv[1])
knowledge_dir = Path(sys.argv[2])
module = sys.argv[3]
plan = plan_path.read_text(encoding="utf-8", errors="ignore")

print(f"# Boundary coverage: {module}")

rules = []
pattern = re.compile(r"(?<![<>=])(?P<op><=|>=|==|<|>)\s*(?P<value>-?\d+)")
if knowledge_dir.is_dir():
    for path in sorted(knowledge_dir.rglob("*.md")):
        for line_number, line in enumerate(
            path.read_text(encoding="utf-8", errors="ignore").splitlines(),
            1,
        ):
            for match in pattern.finditer(line):
                rules.append(
                    (
                        path,
                        line_number,
                        match.group("op"),
                        int(match.group("value")),
                        line.strip(),
                    )
                )

if not rules:
    print("No integer boundary rules found in the configured domain knowledge.")
    print("✅ Skipped")
    raise SystemExit(0)


def present(value: int) -> bool:
    return re.search(rf"(?<!\d){re.escape(str(value))}(?!\d)", plan) is not None


failures = 0
for path, line_number, operator, value, source in rules:
    if operator == "<":
        expected = (value - 1, value)
    elif operator == "<=":
        expected = (value, value + 1)
    elif operator == ">=":
        expected = (value - 1, value)
    elif operator == ">":
        expected = (value, value + 1)
    else:
        # Equality requires the exact value and one explicit non-equal neighbor.
        expected = (value, value + 1)

    missing = [candidate for candidate in expected if not present(candidate)]
    relative = f"{path.name}:{line_number}"
    if missing:
        print(
            f"❌ {relative} {operator} {value} — "
            f"missing contract value(s): {', '.join(map(str, missing))}"
        )
        failures += 1
    else:
        print(
            f"✅ {relative} {operator} {value} — "
            f"covered by {expected[0]} and {expected[1]}"
        )

if failures:
    print(f"❌ {failures} boundary rule(s) are not covered on both sides.")
    raise SystemExit(1)

print("✅ Every numeric boundary is covered on both sides.")
PYEOF
