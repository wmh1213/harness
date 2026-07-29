#!/bin/bash
# Check contract-to-test coverage and THEN-to-assertion completeness.

set -e

HARNESS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
source "$HARNESS_DIR/lib/config.sh"

TASK_ID="${1:-}"
MODULE="${2:-}"
if [ -z "$TASK_ID" ] || [ -z "$MODULE" ]; then
  echo "Usage: $0 <task-id> <module>"
  exit 1
fi

PLAN_ROOT="$(harness_config_get "paths.test_plans" "harness/test-plans")"
PLAN_FILE="$(harness_abs_path "${PLAN_ROOT}/${MODULE}-test-plan.md")"
if [ ! -f "$PLAN_FILE" ]; then
  PLAN_FILE="$HARNESS_DIR/runtime/context/${TASK_ID}-test-plan-handoff.md"
fi
if [ ! -f "$PLAN_FILE" ]; then
  echo "Test plan not found for task $TASK_ID and module $MODULE."
  exit 1
fi

TEST_ROOTS=()
while IFS= read -r root; do
  [ -n "$root" ] && TEST_ROOTS+=("$(harness_abs_path "$root")")
done < <(harness_config_list "paths.test_roots")

if [ ${#TEST_ROOTS[@]} -eq 0 ]; then
  echo "No paths.test_roots configured in harness.config.json."
  exit 1
fi

python3 - "$PLAN_FILE" "$TASK_ID" "${TEST_ROOTS[@]}" <<'PYEOF'
from pathlib import Path
import re
import sys

plan_path = Path(sys.argv[1])
task_id = sys.argv[2]
test_roots = [Path(value) for value in sys.argv[3:]]
plan = plan_path.read_text(encoding="utf-8", errors="ignore")

heading_pattern = re.compile(
    r"^#{1,6}\s+(CONTRACT-(\d+))\b.*$",
    re.MULTILINE | re.IGNORECASE,
)
headings = list(heading_pattern.finditer(plan))
if not headings:
    print(f"No CONTRACT-N headings found in {plan_path}.")
    raise SystemExit(1)


def then_expectation_count(block: str) -> int:
    match = re.search(
        r"(?:\*\*)?THEN(?:（[^）]*）)?(?:\*\*)?\s*:?(.*?)(?="
        r"^\s*(?:[-*]\s*)?(?:\*\*)?(?:回溯验证|Traceability|Verification)|\Z)",
        block,
        re.MULTILINE | re.DOTALL | re.IGNORECASE,
    )
    if not match:
        return 0
    then_block = match.group(1)
    bullets = re.findall(r"^\s*[-*]\s+\S.*$", then_block, re.MULTILINE)
    if bullets:
        return len(bullets)
    nonempty = [
        line
        for line in then_block.splitlines()
        if line.strip() and not line.lstrip().startswith("#")
    ]
    return max(1, len(nonempty))


contracts = []
for index, heading in enumerate(headings):
    end = headings[index + 1].start() if index + 1 < len(headings) else len(plan)
    block = plan[heading.start():end]
    contracts.append(
        {
            "id": heading.group(1).upper(),
            "number": int(heading.group(2)),
            "expected": then_expectation_count(block),
        }
    )

test_files = []
for root in test_roots:
    if not root.is_dir():
        continue
    for path in root.rglob("*"):
        if not path.is_file() or path.name.startswith("."):
            continue
        try:
            text = path.read_text(encoding="utf-8")
        except (UnicodeDecodeError, OSError):
            continue
        test_files.append((path, text))

if not test_files:
    print("No readable test files found in the configured test roots.")
    raise SystemExit(1)

assertion_pattern = re.compile(
    r"\b(?:"
    r"assert\w*(?:\s*\(|\s+)|"
    r"expect\s*[\.(]|"
    r"verify\w*\s*\(|"
    r"should\s*[\.(]|"
    r"require\w*\s*[\.(]|"
    r"check\s*\(|"
    r"must\s*[\.(]"
    r")",
    re.IGNORECASE,
)

print(f"# Contract assertion check: {task_id}")
print(f"Plan: {plan_path}")
print(f"Contracts: {len(contracts)}")
print()

passed = 0
failed = 0
for contract in contracts:
    contract_id = contract["id"]
    number = contract["number"]
    marker = re.compile(re.escape(contract_id), re.IGNORECASE)
    method = re.compile(
        rf"(?:contract[_-]?0*{number}\b|testContract[_-]?0*{number}\b)",
        re.IGNORECASE,
    )

    matched = None
    for path, text in test_files:
        hit = marker.search(text) or method.search(text)
        if hit:
            matched = (path, text, hit)
            break

    if matched is None:
        print(f"❌ {contract_id}: no matching test")
        failed += 1
        continue

    path, text, hit = matched
    line_start = text.count("\n", 0, hit.start())
    lines = text.splitlines()
    snippet_start = max(0, line_start - 10)
    snippet_end = min(len(lines), line_start + 120)

    # Stop before the next contract marker so assertions from another contract
    # cannot make this contract appear complete.
    for candidate in range(line_start + 1, snippet_end):
        if re.search(r"\bCONTRACT-\d+\b", lines[candidate], re.IGNORECASE):
            snippet_end = candidate
            break

    snippet = "\n".join(lines[snippet_start:snippet_end])
    then_comments = len(
        re.findall(r"(?:#|//|/\*)\s*THEN\b", snippet, re.IGNORECASE)
    )
    assertion_count = len(assertion_pattern.findall(snippet))
    observed = max(then_comments, assertion_count)
    expected = contract["expected"]

    relative = str(path)
    if expected == 0:
        print(f"❌ {contract_id}: test found, but contract has no decidable THEN")
        failed += 1
    elif observed < expected:
        print(
            f"❌ {contract_id}: THEN {expected} → assertions {observed} "
            f"({relative})"
        )
        failed += 1
    else:
        print(
            f"✅ {contract_id}: THEN {expected} → assertions {observed} "
            f"({relative})"
        )
        passed += 1

print()
print(f"Result: {passed}/{len(contracts)} contracts fully mapped")
if failed:
    print(f"❌ {failed} contract(s) are missing tests or assertions.")
    raise SystemExit(1)
print("✅ Every contract has a test and enough assertions for its THEN items.")
PYEOF
