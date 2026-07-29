# Project profiles

A profile contains optional gates and tools for a specific technology stack,
architecture, or organization.

```text
profiles/<name>/
├── hooks.conf
└── tools/
    └── optional-check.sh
```

Profiles are not part of the portable core and are never enabled implicitly.

From the toolkit source repository:

```bash
./bin/harness profile list
./bin/harness profile apply <name> /path/to/project
```

Applying a profile copies its tools into the installed Harness, stores its gate
file as `harness/hooks/profile-<name>.conf`, and updates `paths.hooks` in the
project configuration.
