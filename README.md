# DevKit Core

Universal, project-local DevKit engine. One toolkit, one `.devkit/` instance per
project, no central project registry.

## What it does

- Creates a project-local `.devkit/` workspace.
- Creates `.devkit/` as its own Git repository, separate from every product
  repository.
- Vendors the engine into `.devkit/engine/` by default.
- Generates `AGENTS.md`, `.opencode/` and `.openclaude/` links from a small
  project config.
- Generates a default `project-devkit` agent that owns only the `.devkit`
  repository.
- Supports plain folders, independent Git repositories, mixed workspaces and
  Git superprojects.
- Links external files and folders into the workspace with live links.
- Handles private docs, external datasets and secret references without storing
  secret values.
- Collects private project data with a copy, hash, commit and separate approved
  deletion.
- Validates links, folder targets, Git excludes, the project DevKit repository
  and private-data rules.
- Routes every `.devkit` Git operation through a scoped gateway with `manual`,
  `ask` and `auto` modes.
- Creates sanitized local reports that can be sent to the `devkit-core`
  maintainer through a local inbox or a prepared issue body.

Git is required for every project, including plain folders, because `.devkit/`
is always a Git repository.

## Quick start

```powershell
# From this repository
.\devkit.ps1 init -Path C:\dev\my-project -WorkspaceKind plain
# Edit C:\dev\my-project\.devkit\config.json and .devkit\profile\AGENTS.md
.\devkit.ps1 setup -Path C:\dev\my-project
.\devkit.ps1 validate -Path C:\dev\my-project
```

`init` writes `.devkit/config.json`, the project profile, the vendored engine
and the initial `.devkit` Git commit. The parent project excludes `/.devkit`
through `.git/info/exclude`. Edit the config, then run `setup`.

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
| `devkit.ps1 init` | Create `.devkit/config.json`, the profile, the engine and the DevKit Git repository |
| `devkit.ps1 setup` | Generate `AGENTS.md`, OpenCode/OpenClaude config and links; repair the DevKit repository |
| `devkit.ps1 validate` | Check links, generated config, excludes, the DevKit repository and private data |
| `devkit.ps1 doctor` | Check PowerShell, Git, symlink support and the DevKit repository |
| `devkit.ps1 git` | Run a policy-checked Git command against `.devkit` |
| `devkit.ps1 private` | Collect, verify, prune, restore or list private project data |
| `devkit.ps1 report` | Write, list or send a sanitized maintainer report |
| `devkit.ps1 version` | Print the engine version |

## Project DevKit repository

`.devkit/` is its own Git repository. It is not a submodule and is never tracked
by a product repository. It tracks the config, profile, private data, local
reports and its own `.gitignore`. It ignores the engine, generated files,
mounts, state and local overrides.

All Git operations go through the gateway:

```powershell
# Vendored engine
C:\dev\my-project\.devkit\engine\devkit-git.ps1 --devkit-project C:\dev\my-project status

# Engine CLI
C:\dev\my-project\.devkit\engine\devkit.ps1 git -Path C:\dev\my-project -GitArgumentsJson '["status"]'
```

`git.mode` controls what runs automatically:

| Mode | Behaviour |
|---|---|
| `manual` | Reads run; writes are printed for the user to run manually |
| `ask` | Reads run; every write, remote or destructive action needs approval |
| `auto` | Routine writes run; remote, destructive, credential, submodule and force operations still need approval |

Exit code `3` means approval is required. Exit code `4` means the gateway denied
the command. Never bypass a denial.

## Engine modes

Vendored is the default. The engine is copied into the project and the project
is self-contained.

```json
"engine": { "mode": "vendored", "version": "0.3.0" }
```

Global is opt-in. Install the engine once with `bootstrap/Install-DevKit.ps1`
and set:

```json
"engine": { "mode": "global", "version": "0.3.0" }
```

The global engine, backups and command shims live under `%USERPROFILE%\.devkit`
by default. Set `DEVKIT_HOME` to use a different directory.

## Repository layout

```text
devkit-core/
├── devkit.ps1          # CLI entry point
├── devkit-git.ps1      # scoped Git gateway wrapper
├── src/                # engine module, commands, libraries
├── templates/          # project scaffold, agents, skills, tool config
├── bootstrap/          # optional global engine install
├── examples/           # example project configs
├── docs/               # user documentation
└── tests/              # disposable tests
```

## Safety

- The engine never stores a list of projects.
- It never stores secret values; only environment variable names.
- It never adds private path rules to a tracked `.gitignore`; it uses
  `.git/info/exclude`.
- It never operates on a product repository through the DevKit Git gateway.
- It refuses to replace tracked paths.
- It backs up existing paths before `-Force` replacement.
- It creates sanitized reports without project paths, names, URLs, secrets or
  file contents.
