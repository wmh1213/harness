# Portable Harness tools

These tools are installed and used by the default project-agnostic profile:

| Tool | Purpose |
|---|---|
| `knowledge-loader.sh` | Find relevant module and shared knowledge |
| `spec-scaffold.sh` | Create a design document at the configured path |
| `design-selfcheck.sh` | Check minimum design structure and traceability |
| `layer-guard.sh` | Apply configured forbidden-dependency rules |
| `contract-validator.sh` | Validate result-contract structure |
| `coverage-matrix.sh` | Show rule coverage dimensions |
| `boundary-check.sh` | Compare numeric knowledge boundaries with test plans |
| `trace-check.sh` | Display contract results with cited knowledge |
| `assertion-check.sh` | Map contracts to executable tests and assertions |
| `parallel-safety-check.sh` | Detect module and file overlap across tasks |

Specialized adapters live under `profiles/`. They are not installed by the
generic installer or enabled by the default gate profile.
