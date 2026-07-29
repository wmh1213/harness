# Harness

Harness is a project-agnostic development workflow for AI coding agents. It
combines explicit roles, a state machine, structured handoffs, configurable
quality gates, project knowledge, and an auditable task history.

It does not start agents by itself. Your AI coding environment performs the
work; Harness controls the workflow and verifies stage outputs.

## What it provides

- A 13-state delivery lifecycle with two explicit rejection paths.
- Separate architecture, implementation, test design, test execution, and
  acceptance responsibilities.
- JSON task manifests and Markdown handoffs.
- Blocking and advisory shell gates.
- Configurable project paths, commands, role permissions, and architecture
  rules.
- A reusable project knowledge and lessons-learned loop.

## Install

From this toolkit repository:

```bash
./bin/harness install /path/to/project my-project
```

The installer creates:

- `/path/to/project/harness/` — workflow implementation and project data.
- `/path/to/project/harness.config.json` — project-specific configuration.

Installation is non-destructive: existing knowledge, runtime manifests, test
plans, test reports, lessons, and configuration are preserved.

## Configure

Review `harness.config.json`:

```json
{
  "schema_version": 1,
  "project": {
    "name": "my-project"
  },
  "paths": {
    "design": "docs/design",
    "source_roots": ["src/main"],
    "test_roots": ["src/test"],
    "test_plans": "harness/test-plans",
    "test_reports": "harness/test-reports",
    "knowledge": "harness/knowledge"
  },
  "commands": {
    "compile": "./gradlew compileJava",
    "test_compile": "./gradlew compileTestJava",
    "test": "./gradlew test",
    "build": "./gradlew build"
  }
}
```

Java, JavaScript, Python, Go, Rust, monorepos, and other layouts are supported
by changing these values. Empty commands are allowed.

Run diagnostics:

```bash
./harness/bin/harness check
./harness/bin/harness config show
./harness/bin/harness config get commands.test
```

## Use

```bash
# Create a task
./harness/bin/harness init TASK-001 payments "Make capture idempotent"

# Inspect status and current gates
./harness/bin/harness status TASK-001
./harness/bin/harness gates TASK-001

# Register current-stage outputs before advancing
./harness/bin/harness artifacts TASK-001 \
  harness/runtime/context/TASK-001-design-handoff.md

# Advance after gates pass
./harness/bin/harness advance TASK-001 --notes "Design completed and reviewed"

# Get the next role's context
./harness/bin/harness context TASK-001
```

## Lifecycle

```text
REQUIREMENTS → DESIGN → DESIGN_REVIEW → CODE → CODE_REVIEW
→ TEST_PLAN → CONTRACT_REVIEW → TEST_CODE → TEST_VALIDATION → DONE
```

Allowed rejection paths:

```text
CONTRACT_REVIEW → TEST_PLAN
TEST_VALIDATION → DEFECT_ANALYSIS → DEFECT_CONFIRM
→ DEFECT_FIX → TEST_VALIDATION
```

See [agents/README.md](agents/README.md),
[workflows/state-machine.md](workflows/state-machine.md), and
[context/README.md](context/README.md).

## Default gates

The portable default profile checks:

- Relevant knowledge is discoverable.
- Design documents have minimum structure and traceability.
- Configured architecture roots avoid forbidden dependencies.
- Result contracts are complete and traceable.
- Boundary coverage is visible.
- Approved contracts have executable tests and assertions.

Edit `harness/hooks/hooks.conf`, or point `paths.hooks` to another file, to add
project-specific checks.

## Project-specific profiles

Specialized checks should be opt-in profiles rather than assumptions in the
core. The original EXIO UserAuth gate set is retained under
`profiles/exio-userauth/` in this source repository as a migration reference;
it is not installed or enabled by default.

```bash
./bin/harness profile list
./bin/harness profile apply exio-userauth /path/to/compatible-project
```

## Requirements

- Bash 3.2 or newer.
- Python 3 for JSON handling.
- Standard Unix tools such as `find`, `grep`, `sed`, and `sort`.
