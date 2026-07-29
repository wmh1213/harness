#!/bin/bash
# Create a project-agnostic design document scaffold.

set -e

HARNESS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
source "$HARNESS_DIR/lib/config.sh"

MODULE="${1:-}"
CASE_NAME="${2:-}"
if [ -z "$MODULE" ]; then
  echo "Usage: $0 <module> [case]"
  exit 1
fi

DESIGN_ROOT="$(harness_config_get "paths.design" "docs/design")"
PROJECT_NAME="$(harness_config_get "project.name" "project")"
OUTPUT_DIR="$(harness_abs_path "${DESIGN_ROOT}/${MODULE}")"
OUTPUT="$OUTPUT_DIR/design.md"

if [ -f "$OUTPUT" ]; then
  echo "Design document already exists: ${DESIGN_ROOT}/${MODULE}/design.md"
  exit 1
fi

mkdir -p "$OUTPUT_DIR"

python3 - "$OUTPUT" "$PROJECT_NAME" "$MODULE" "$CASE_NAME" <<'PYEOF'
import sys

output, project, module, case_name = sys.argv[1:5]
content = f"""# {module} design

## 1. Overview

- Project: {project}
- Module: {module}
- Case: {case_name or "N/A"}
- Context:
- Scope:
- Non-goals:

## 2. Requirements and rules

| ID | Requirement or rule | Source |
|---|---|---|
| R1 |  |  |

## 3. Proposed design

### Components and dependencies

### Public interfaces

### Compatibility

## 4. Data and state

### Data model

### State transitions

### Migration and rollback

## 5. Failure handling

- Validation:
- Errors:
- Retry and timeout:
- Idempotency and concurrency:
- Security:
- Observability:

## 6. Verification and acceptance

- [ ] GIVEN ... WHEN ... THEN ...

## 7. References and traceability

- Requirement/specification:
- Project knowledge:
- Existing implementation:
- Open questions:
"""

with open(output, "w", encoding="utf-8") as fh:
    fh.write(content)
PYEOF

echo "Created ${DESIGN_ROOT}/${MODULE}/design.md"
echo "Run: ./harness/tools/design-selfcheck.sh $MODULE"
