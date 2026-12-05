# Getting started

DevKit Core is a project-local development toolkit. Each project gets its own
`.devkit/` directory, its own config and its own generated agent configuration.
There is no central project registry.

## Requirements

- Windows 10 or Windows 11.
- Windows PowerShell 5.1 or PowerShell 7+.
- Git is optional for plain folders. It is required for Git repositories,
  multi-repository workspaces and superprojects.
- No administrator rights are required for the default setup. DevKit uses a
  directory junction when symbolic links are unavailable.

## Install the engine

### Vendored mode (default)

Clone the engine once and run it against the project:

```powershell
git clone <devkit-core-url> C:\tools\devkit-core
C:\tools\devkit-core\devkit.ps1 init -Path C:\dev\my-project
```

`init` copies the engine into `C:\dev\my-project\.devkit\engine\`. The project is
then self-contained and does not depend on the clone. If the target directory
does not exist, `init` creates it.

### Global mode (opt-in)

```powershell
C:\tools\devkit-core\bootstrap\Install-DevKit.ps1 -AddToPath
devkit init -Path C:\dev\my-project -EngineMode global
```

The global engine lives in `%USERPROFILE%\.devkit\engine`. Set
`engine.mode` to `global` in the project config. Do not mix modes in one
project. Set the `DEVKIT_HOME` environment variable to move the global engine,
backups and command shim to a different directory, for example in CI or tests.

## First setup

```powershell
# 1. Create the project-local config and engine
C:\tools\devkit-core\devkit.ps1 init -Path C:\dev\my-project

# 2. Edit the config and the project profile
notepad C:\dev\my-project\.devkit\config.json
notepad C:\dev\my-project\.devkit\profile\AGENTS.md
notepad C:\dev\my-project\.devkit\profile\CONTEXT.md

# 3. Generate the agent layer
C:\dev\my-project\.devkit\engine\devkit.ps1 setup -Path C:\dev\my-project

# 4. Validate
C:\dev\my-project\.devkit\engine\devkit.ps1 validate -Path C:\dev\my-project
```

After `setup`, the project root contains:

| Path | Meaning |
|---|---|
| `AGENTS.md` | Generated instructions: core rules plus `.devkit/profile/AGENTS.md` |
| `WORKSPACE_CONTEXT.md` | Generated copy of `.devkit/profile/CONTEXT.md` |
| `.opencode/` | Generated OpenCode config, agents and skills |
| `.openclaude/` | Generated OpenClaude config, when enabled |
| `.devkit/generated/` | Generated source files |
| `.devkit/state.json` | Setup state and config hash |
| `.devkit/engine/` | Vendored engine, in vendored mode |

When `init` is run with `-PrivateData docs`, the project context is created at
`.devkit/private/context/CONTEXT.md` instead of `.devkit/profile/CONTEXT.md`, and
`instructions.context` points to it. Edit that file before `setup`.

The root links are excluded through the local Git exclude file when the project
is a Git repository. They are never committed.

## Plain folder

A plain folder needs no Git:

```powershell
New-Item -ItemType Directory C:\dev\notes
C:\tools\devkit-core\devkit.ps1 init -Path C:\dev\notes -WorkspaceKind plain
C:\dev\notes\.devkit\engine\devkit.ps1 setup -Path C:\dev\notes
C:\dev\notes\.devkit\engine\devkit.ps1 validate -Path C:\dev\notes
```

## Multiple repositories

1. Create the repositories under the project root.
2. Add them to `repositories` in `.devkit/config.json`.
3. Add a profile for each repository at
   `.devkit/profile/repos/<repository-id>/AGENTS.md`.
4. Run `setup`.

```json
"workspace": { "kind": "multi-repo", "root": ".", "create": true },
"repositories": [
  { "id": "api", "path": "api", "kind": "git", "required": true },
  { "id": "web", "path": "web", "kind": "git", "required": true }
]
```

Each repository gets an `AGENTS.md` link to its profile, and the link is added
to that repository's `.git/info/exclude`. The profile should point readers back
to the workspace root `AGENTS.md` and `WORKSPACE_CONTEXT.md`.

## Superproject

Use `"kind": "submodule"` for repositories registered in the root
`.gitmodules`. DevKit verifies that each submodule is initialized at its pinned
commit. It does not move pins.

```json
"workspace": { "kind": "superproject", "root": ".", "create": true },
"repositories": [
  { "id": "api", "path": "api", "kind": "submodule", "required": true }
]
```

## Linked folders

Use `folders` when a folder lives outside the project but must appear inside it.
Add one entry and run `setup` once:

```json
"folders": [
  {
    "id": "docs",
    "source": "D:/project-docs",
    "target": "docs",
    "exclude": true,
    "required": true
  }
]
```

The target is a live link, not a copy. After `setup`:

```text
C:\dev\my-project\docs\guide\new.md
  -> D:\project-docs\guide\new.md
```

Creating a file or subfolder inside `docs/` writes it to the source
immediately. DevKit does not need to rescan the folder. When `exclude` is true,
the target is added to the nearest Git repository's `.git/info/exclude`.

The target must not overlap another folder target or a private-data target, and
must not equal or contain a configured repository. It may live inside a
repository, but it may not contain a `.git` path segment. For example, a folder
link at `docs` cannot also contain a private docs link at `docs/private`.

To manage a folder that already exists inside the workspace without linking it,
use `"mode": "manage"`. DevKit checks that the target exists and excludes it
from Git; it does not create a link or copy anything.

A new top-level folder still needs one `folders` entry. DevKit does not scan the
project and guess which folders to manage.

## Private data

`init -PrivateData docs,datasets,secrets` creates the private-data section in
the config. Fill in the sources and targets, then run `setup`:

```json
"privateData": {
  "docs": { "source": ".devkit/private/docs", "target": "docs/private", "required": false },
  "datasets": [
    { "source": "D:/datasets/research", "target": ".devkit/mounts/research", "access": "read" }
  ],
  "secrets": ["OPENAI_API_KEY"]
}
```

- Private docs are linked into the workspace and excluded from Git.
- Datasets are external read-only mounts. DevKit does not copy them.
- Secrets are environment-variable names only. DevKit never stores values.

See `docs/PRIVATE-DATA.md` for details.

## OpenCode and OpenClaude

OpenCode is enabled by default. Disable it with `-NoOpenCode` at init time, or
set `"tools": { "opencode": false }` in the config.

OpenClaude is disabled by default. Enable it with `-OpenClaude`, or set
`"tools": { "openclaude": true }` in the config.

Both tools read the same generated `AGENTS.md` and repository profiles. The
agent definitions are engine templates; project-specific agents and skills can
be added under `.devkit/profile/agents/` and `.devkit/profile/skills/`. Do not
add files directly under `.opencode/` or `.openclaude/`: `setup` regenerates
those directories.
