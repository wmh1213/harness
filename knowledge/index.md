# Harness toolkit knowledge

This source checkout intentionally contains only generic toolkit knowledge.
Installed projects should replace this index with their own domain, architecture,
constraint, and pattern documentation.

## Architecture

- The state engine owns task lifecycle and gate execution.
- `harness.config.json` owns project-specific paths, commands, and permissions.
- Shell tools must run from the configured project root.
- Specialized technology checks belong in opt-in profiles.

## Compatibility

- Support Bash 3.2 or newer.
- Use Python 3 for safe JSON reads and writes.
- Do not require a specific programming language, build system, or AI product.
