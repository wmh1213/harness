#!/bin/bash
# Install or update Harness in a target project.

set -e

SOURCE_DIR="$(cd "$(dirname "$0")" && pwd)"
TARGET_INPUT="${1:-}"
PROJECT_NAME_INPUT="${2:-}"

if [ -z "$TARGET_INPUT" ]; then
  echo "Usage: $0 <project-path> [project-name]"
  echo "Example: $0 /path/to/my-project my-project"
  exit 1
fi

if [ ! -d "$TARGET_INPUT" ]; then
  echo "Error: target project does not exist: $TARGET_INPUT" >&2
  exit 1
fi

if ! command -v python3 >/dev/null 2>&1; then
  echo "Error: Python 3 is required to install Harness." >&2
  exit 1
fi

PROJECT_ROOT="$(cd "$TARGET_INPUT" && pwd)"
PROJECT_NAME="${PROJECT_NAME_INPUT:-$(basename "$PROJECT_ROOT")}"
TARGET_DIR="${PROJECT_ROOT}/harness"
CONFIG_FILE="${PROJECT_ROOT}/harness.config.json"

if [ "$TARGET_DIR" = "$SOURCE_DIR" ]; then
  echo "Error: source and target Harness directories are the same." >&2
  exit 1
fi

echo "Installing Harness"
echo "  Source:  $SOURCE_DIR"
echo "  Project: $PROJECT_ROOT"
echo "  Name:    $PROJECT_NAME"
echo ""

mkdir -p \
  "$TARGET_DIR/agents" \
  "$TARGET_DIR/bin" \
  "$TARGET_DIR/context" \
  "$TARGET_DIR/feedback" \
  "$TARGET_DIR/hooks" \
  "$TARGET_DIR/knowledge/domain" \
  "$TARGET_DIR/knowledge/architecture" \
  "$TARGET_DIR/knowledge/constraints" \
  "$TARGET_DIR/knowledge/patterns" \
  "$TARGET_DIR/lib" \
  "$TARGET_DIR/runtime/context" \
  "$TARGET_DIR/runtime/tasks" \
  "$TARGET_DIR/test-plans" \
  "$TARGET_DIR/test-reports" \
  "$TARGET_DIR/templates" \
  "$TARGET_DIR/tools" \
  "$TARGET_DIR/workflows"

copy_dir() {
  local source_name="$1"
  if [ -d "$SOURCE_DIR/$source_name" ]; then
    cp -R "$SOURCE_DIR/$source_name/." "$TARGET_DIR/$source_name/"
  fi
}

# Shareable implementation. Project data under knowledge/, runtime/,
# test-plans/, test-reports/, and feedback/lessons-learned.md is preserved.
copy_dir agents
copy_dir bin
copy_dir context
copy_dir lib
copy_dir workflows

cp "$SOURCE_DIR/hooks/README.md" "$TARGET_DIR/hooks/README.md"
cp "$SOURCE_DIR/hooks/file-guard.sh" "$TARGET_DIR/hooks/file-guard.sh"
if [ ! -f "$TARGET_DIR/hooks/hooks.conf" ]; then
  cp "$SOURCE_DIR/hooks/hooks.conf" "$TARGET_DIR/hooks/hooks.conf"
fi

for tool in knowledge-loader spec-scaffold design-selfcheck layer-guard \
  contract-validator coverage-matrix boundary-check trace-check \
  assertion-check parallel-safety-check; do
  cp "$SOURCE_DIR/tools/${tool}.sh" "$TARGET_DIR/tools/${tool}.sh"
done
cp "$SOURCE_DIR/tools/README.md" "$TARGET_DIR/tools/README.md"

cp "$SOURCE_DIR/VERSION" "$TARGET_DIR/VERSION"
cp "$SOURCE_DIR/check.sh" "$TARGET_DIR/check.sh"
cp "$SOURCE_DIR/init.sh" "$TARGET_DIR/init.sh"
cp "$SOURCE_DIR/README.md" "$TARGET_DIR/README.md"
cp "$SOURCE_DIR/feedback/feedback-collect.sh" "$TARGET_DIR/feedback/feedback-collect.sh"

if [ ! -f "$TARGET_DIR/knowledge/index.md" ]; then
  cp "$SOURCE_DIR/templates/knowledge-index.md" "$TARGET_DIR/knowledge/index.md"
fi
if [ ! -f "$TARGET_DIR/feedback/lessons-learned.md" ]; then
  cp "$SOURCE_DIR/templates/lessons-learned.md" "$TARGET_DIR/feedback/lessons-learned.md"
fi

touch "$TARGET_DIR/runtime/tasks/.gitkeep"
touch "$TARGET_DIR/runtime/context/.gitkeep"
touch "$TARGET_DIR/test-plans/.gitkeep"
touch "$TARGET_DIR/test-reports/.gitkeep"

detect_commands() {
  COMPILE_COMMAND=""
  TEST_COMPILE_COMMAND=""
  TEST_COMMAND=""
  BUILD_COMMAND=""

  if [ -x "$PROJECT_ROOT/gradlew" ]; then
    COMPILE_COMMAND="./gradlew compileJava"
    TEST_COMPILE_COMMAND="./gradlew compileTestJava"
    TEST_COMMAND="./gradlew test"
    BUILD_COMMAND="./gradlew build"
  elif [ -x "$PROJECT_ROOT/mvnw" ]; then
    COMPILE_COMMAND="./mvnw -DskipTests compile"
    TEST_COMPILE_COMMAND="./mvnw -DskipTests test-compile"
    TEST_COMMAND="./mvnw test"
    BUILD_COMMAND="./mvnw verify"
  elif [ -f "$PROJECT_ROOT/pom.xml" ]; then
    COMPILE_COMMAND="mvn -DskipTests compile"
    TEST_COMPILE_COMMAND="mvn -DskipTests test-compile"
    TEST_COMMAND="mvn test"
    BUILD_COMMAND="mvn verify"
  elif [ -f "$PROJECT_ROOT/pnpm-lock.yaml" ]; then
    TEST_COMMAND="pnpm test"
    BUILD_COMMAND="pnpm build"
  elif [ -f "$PROJECT_ROOT/yarn.lock" ]; then
    TEST_COMMAND="yarn test"
    BUILD_COMMAND="yarn build"
  elif [ -f "$PROJECT_ROOT/package.json" ]; then
    TEST_COMMAND="npm test"
    BUILD_COMMAND="npm run build"
  elif [ -f "$PROJECT_ROOT/pyproject.toml" ] || [ -f "$PROJECT_ROOT/pytest.ini" ]; then
    TEST_COMMAND="python -m pytest"
  elif [ -f "$PROJECT_ROOT/go.mod" ]; then
    TEST_COMMAND="go test ./..."
    BUILD_COMMAND="go build ./..."
  elif [ -f "$PROJECT_ROOT/Cargo.toml" ]; then
    TEST_COMMAND="cargo test"
    BUILD_COMMAND="cargo build"
  fi
}

detect_paths() {
  SOURCE_ROOT="src"
  TEST_ROOT="tests"

  if [ -d "$PROJECT_ROOT/src/main" ]; then
    SOURCE_ROOT="src/main"
  fi
  if [ -d "$PROJECT_ROOT/src/test" ]; then
    TEST_ROOT="src/test"
  elif [ -d "$PROJECT_ROOT/test" ]; then
    TEST_ROOT="test"
  fi
}

detect_commands
detect_paths

if [ ! -f "$CONFIG_FILE" ]; then
  python3 - "$CONFIG_FILE" "$PROJECT_NAME" "$SOURCE_ROOT" "$TEST_ROOT" \
    "$COMPILE_COMMAND" "$TEST_COMPILE_COMMAND" "$TEST_COMMAND" "$BUILD_COMMAND" <<'PYEOF'
import json
import sys

(
    path,
    project_name,
    source_root,
    test_root,
    compile_command,
    test_compile_command,
    test_command,
    build_command,
) = sys.argv[1:9]

data = {
    "schema_version": 1,
    "project": {
        "name": project_name,
        "description": "",
        "key_prefix": project_name,
        "tech_stack": [],
    },
    "paths": {
        "hooks": "harness/hooks/hooks.conf",
        "design": "docs/design",
        "specs": ["docs"],
        "source_roots": [source_root],
        "test_roots": [test_root],
        "test_plans": "harness/test-plans",
        "test_reports": "harness/test-reports",
        "knowledge": "harness/knowledge",
    },
    "commands": {
        "compile": compile_command,
        "test_compile": test_compile_command,
        "test": test_command,
        "build": build_command,
    },
    "skills": {
        "coding_standard": "",
        "unit_test": "",
        "sql_linter": "",
        "git_workflow": "",
        "service_naming": "",
    },
    "checks": {
        "api_path_regex": "",
        "min_design_sources": 2,
    },
    "architecture": {
        "domain_roots": [],
        "forbidden_imports": [],
    },
    "roles": {
        "PM": [],
        "ARCHITECT": ["docs/design/", source_root.rstrip("/") + "/"],
        "DEVELOPER": [source_root.rstrip("/") + "/"],
        "TEST_DESIGNER": [
            "harness/test-plans/",
            "harness/runtime/context/",
        ],
        "TEST_EXECUTOR": [
            test_root.rstrip("/") + "/",
            "harness/runtime/context/",
        ],
        "TEST_VALIDATOR": [
            "harness/test-reports/",
            "harness/runtime/context/",
        ],
    },
}

with open(path, "w", encoding="utf-8") as fh:
    json.dump(data, fh, ensure_ascii=False, indent=2)
    fh.write("\n")
PYEOF
  echo "  Created harness.config.json"
else
  echo "  Preserved existing harness.config.json"
fi

chmod +x \
  "$TARGET_DIR/bin/harness" \
  "$TARGET_DIR/check.sh" \
  "$TARGET_DIR/init.sh" \
  "$TARGET_DIR/workflows/state-engine.sh" \
  "$TARGET_DIR/hooks/file-guard.sh" \
  "$TARGET_DIR/feedback/feedback-collect.sh" \
  "$TARGET_DIR/tools/"*.sh

echo ""
echo "Harness installed successfully."
echo "Next:"
echo "  1. Review $CONFIG_FILE"
echo "  2. Run $TARGET_DIR/bin/harness check"
echo "  3. Create a task with $TARGET_DIR/bin/harness init TASK-001 module \"Task title\""
