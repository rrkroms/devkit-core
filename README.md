# DevKit Core

Universal, project-local DevKit engine. One toolkit, one `.devkit/` instance per
project, no central project registry.

## What it does

- Creates a project-local `.devkit/` workspace.
- Vendors the engine into `.devkit/engine/` by default.
- Generates `AGENTS.md`, `.opencode/` and `.openclaude/` links from a small
  project config.
- Supports plain folders, independent Git repositories, mixed workspaces and
  Git superprojects.
- Links external files and folders into the workspace with live links.
- Handles private docs, external datasets and secret references without storing
  secret values.
- Validates links, folder targets, Git excludes and private-data rules.

## Quick start

```powershell
# From this repository
.\devkit.ps1 init -Path C:\dev\my-project -WorkspaceKind plain
# Edit C:\dev\my-project\.devkit\config.json and .devkit\profile\AGENTS.md
.\devkit.ps1 setup -Path C:\dev\my-project
.\devkit.ps1 validate -Path C:\dev\my-project
```

`init` writes `.devkit/config.json`, the project profile and the vendored
engine. Edit the config, then run `setup`.

## Documentation

- [Getting started](docs/GETTING-STARTED.md)
- [Commands](docs/COMMANDS.md)
- [Configuration](docs/CONFIGURATION.md)
- [Architecture](docs/ARCHITECTURE.md)
- [Private data](docs/PRIVATE-DATA.md)
- [Troubleshooting](docs/TROUBLESHOOTING.md)

## Commands

| Command | Purpose |
|---|---|
| `devkit.ps1 init` | Create `.devkit/config.json`, the profile and the vendored engine |
| `devkit.ps1 setup` | Generate `AGENTS.md`, OpenCode/OpenClaude config and links |
| `devkit.ps1 validate` | Check links, generated config, excludes and private data |
| `devkit.ps1 doctor` | Check PowerShell, Git and symlink support |
| `devkit.ps1 version` | Print the engine version |

## Engine modes

Vendored is the default. The engine is copied into the project and the project
is self-contained.

```json
"engine": { "mode": "vendored", "version": "0.1.0" }
```

Global is opt-in. Install the engine once with `bootstrap/Install-DevKit.ps1`
and set:

```json
"engine": { "mode": "global", "version": "0.1.0" }
```

The global engine, backups and command shim live under `%USERPROFILE%\.devkit`
by default. Set `DEVKIT_HOME` to use a different directory.

## Repository layout

```text
devkit-core/
├── devkit.ps1
├── src/              # engine module, commands, libraries, schemas
├── templates/        # project scaffold, agents, skills, tool config
├── bootstrap/        # optional global engine install
├── examples/         # example project configs
├── docs/             # user documentation
└── tests/            # disposable tests
```

## Safety

- The engine never stores a list of projects.
- It never stores secret values; only environment variable names.
- It never adds private path rules to a tracked `.gitignore`; it uses
  `.git/info/exclude`.
- It refuses to replace tracked paths.
- It backs up existing paths before `-Force` replacement.
