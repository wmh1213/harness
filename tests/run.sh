#!/bin/bash
# Portable integration smoke test.

set -e

TOOLKIT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TEST_TMP="$(mktemp -d)"
trap 'rm -rf "$TEST_TMP"' EXIT

PROJECT_DIR="$TEST_TMP/sample-project"
mkdir -p "$PROJECT_DIR/src/main" "$PROJECT_DIR/src/test"

"$TOOLKIT_DIR/init.sh" "$PROJECT_DIR" sample-project >/dev/null
cd "$PROJECT_DIR"

./harness/bin/harness check >/dev/null
./harness/bin/harness init TASK-001 sample "Portable workflow smoke test" >/dev/null
./harness/bin/harness log TASK-001 "Created from requirements document" >/dev/null
./harness/bin/harness status TASK-001 | grep -q "Created from requirements document"

if ./harness/bin/harness artifacts TASK-001 does/not/exist.md >/dev/null 2>&1; then
  echo "artifacts unexpectedly accepted a missing path" >&2
  exit 1
fi

# Artifacts are staged before advance and must be attached to the stage that is
# about to complete.
python3 - <<'PYEOF'
from pathlib import Path

path = Path("harness/runtime/context/TASK-001-requirements.md")
path.write_text("# Requirements\n", encoding="utf-8")
PYEOF
./harness/bin/harness artifacts TASK-001 \
  harness/runtime/context/TASK-001-requirements.md >/dev/null
./harness/bin/harness advance TASK-001 \
  --notes "Handles quotes safely: ''' and \"quoted text\"" >/dev/null

python3 - <<'PYEOF'
import json

with open("harness/runtime/tasks/TASK-001.json", encoding="utf-8") as fh:
    task = json.load(fh)
assert task["current_stage"] == "DESIGN"
assert task["history"][0]["artifacts"] == [
    "harness/runtime/context/TASK-001-requirements.md"
]
assert "'''" in task["history"][0]["notes"]
PYEOF

./harness/tools/spec-scaffold.sh sample >/dev/null
./harness/tools/design-selfcheck.sh sample >/dev/null
./harness/bin/harness artifacts TASK-001 docs/design/sample/design.md >/dev/null
./harness/bin/harness advance TASK-001 --notes "Design complete" >/dev/null
./harness/bin/harness advance TASK-001 --notes "Design review complete" >/dev/null
./harness/bin/harness advance TASK-001 --notes "Implementation complete" >/dev/null
./harness/bin/harness advance TASK-001 --notes "Code review complete" >/dev/null

python3 - <<'PYEOF'
from pathlib import Path

plan = """# Sample test plan

## Rules

- R1: saving a value returns that value.

### CONTRACT-001 — returns saved value

- Rule source: R1 in docs/design/sample/design.md
- GIVEN: a valid value
- WHEN: the value is saved
- THEN:
  - the returned value equals the saved value
- Traceability verification: directly verifies R1
"""
Path("harness/test-plans/sample-test-plan.md").write_text(plan, encoding="utf-8")
PYEOF

./harness/bin/harness artifacts TASK-001 \
  harness/test-plans/sample-test-plan.md >/dev/null
./harness/bin/harness advance TASK-001 --notes "Contracts complete" >/dev/null
./harness/bin/harness advance TASK-001 --notes "Contract review complete" >/dev/null

python3 - <<'PYEOF'
from pathlib import Path

test = """def test_contract_001():
    # CONTRACT-001
    actual = "value"
    assert actual == "value"
"""
Path("src/test/test_sample.py").write_text(test, encoding="utf-8")
PYEOF

./harness/tools/assertion-check.sh TASK-001 sample >/dev/null
./harness/bin/harness advance TASK-001 --notes "Test code complete" >/dev/null
./harness/bin/harness advance TASK-001 --notes "Validation complete" >/dev/null

python3 - <<'PYEOF'
import json

with open("harness/runtime/tasks/TASK-001.json", encoding="utf-8") as fh:
    task = json.load(fh)
assert task["current_stage"] == "DONE"
assert len(task["history"]) == 9
PYEOF

./harness/hooks/file-guard.sh DEVELOPER src/main/example.txt >/dev/null
if ./harness/hooks/file-guard.sh DEVELOPER src/test/example.txt >/dev/null; then
  echo "file guard unexpectedly allowed a test write for DEVELOPER" >&2
  exit 1
fi

./harness/bin/harness init TASK-REJECT sample "Reject safety" >/dev/null
./harness/bin/harness recover TASK-REJECT CONTRACT_REVIEW \
  --reason "Test ''' safe recovery" >/dev/null
./harness/bin/harness reject TASK-REJECT "Rule ''' needs revision" >/dev/null
python3 - <<'PYEOF'
import json

with open("harness/runtime/tasks/TASK-REJECT.json", encoding="utf-8") as fh:
    task = json.load(fh)
assert task["current_stage"] == "TEST_PLAN"
assert task["issues"][-1]["reason"] == "Rule ''' needs revision"
PYEOF

# Reinstalling updates the core but preserves project-owned configuration,
# hooks, knowledge, runtime data, plans, reports, and lessons.
python3 - <<'PYEOF'
import json
from pathlib import Path

config_path = Path("harness.config.json")
config = json.loads(config_path.read_text(encoding="utf-8"))
config["project"]["description"] = "preserve-me"
config_path.write_text(
    json.dumps(config, ensure_ascii=False, indent=2) + "\n",
    encoding="utf-8",
)
with Path("harness/hooks/hooks.conf").open("a", encoding="utf-8") as fh:
    fh.write("\n# preserve-custom-hooks\n")
Path("harness/knowledge/custom.md").write_text("preserve knowledge\n", encoding="utf-8")
PYEOF

"$TOOLKIT_DIR/init.sh" "$PROJECT_DIR" sample-project >/dev/null
python3 - <<'PYEOF'
import json
from pathlib import Path

config = json.loads(Path("harness.config.json").read_text(encoding="utf-8"))
assert config["project"]["description"] == "preserve-me"
assert "preserve-custom-hooks" in Path("harness/hooks/hooks.conf").read_text(
    encoding="utf-8"
)
assert Path("harness/knowledge/custom.md").exists()
assert Path("harness/runtime/tasks/TASK-001.json").exists()
assert Path("harness/test-plans/sample-test-plan.md").exists()
PYEOF

"$TOOLKIT_DIR/bin/harness" profile apply exio-userauth "$PROJECT_DIR" >/dev/null
python3 - <<'PYEOF'
import json
from pathlib import Path

config = json.loads(Path("harness.config.json").read_text(encoding="utf-8"))
assert config["paths"]["hooks"] == "harness/hooks/profile-exio-userauth.conf"
assert Path("harness/tools/schema-alignment-check.sh").exists()
PYEOF
./harness/bin/harness check >/dev/null

echo "✅ Harness integration smoke test passed."
