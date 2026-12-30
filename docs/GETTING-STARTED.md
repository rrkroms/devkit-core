# Getting started

DevKit Core is a project-local development toolkit. Each project gets its own
`.devkit/` directory, its own config, its own Git repository and its own
generated agent configuration. There is no central project registry.

DevKit ships as a ROMS runtime package. The installed runtime is the default
engine; a project can opt into a portable copy.

## Requirements

- Windows 10 or Windows 11.
- Windows PowerShell 5.1 or PowerShell 7+.
- Git in `PATH`. Git is required for every project, including plain folders,
  because `.devkit/` is always its own Git repository.
- The ROMS package installer for a system installation.
- Network access to the pinned skill repository during the first `setup`, and
  on later `setup` runs for skills that track stable release tags.
- No administrator rights are required for the default setup. DevKit uses a
  directory junction when symbolic links are unavailable.

## Install the system runtime

Install a package you built or received:

```powershell
roms install .\build\devkit-<version>.rms
devkit version
```

The package installs to `C:\roms\devkit` and creates the `devkit` shim under
`C:\roms\bin`. The package name is `devkit`, the command is `devkit`
and the shim priority is 100. There are no hooks, environment variables or
post-install scripts.

A core checkout is not a runtime. The `core` role refuses runtime commands, so
build and extract the package or use an installed runtime. To build the package
from a core checkout:

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File src\Core\Build-Package.ps1
```

## First setup

```powershell
# 1. Create the project-local config and DevKit Git repository
devkit init -Path C:\dev\my-project

# 2. Edit the config and the project profile
notepad C:\dev\my-project\.devkit\config.json
notepad C:\dev\my-project\.devkit\profile\AGENTS.md
notepad C:\dev\my-project\.devkit\profile\CONTEXT.md

# 3. Install mandatory skills and generate the agent layer
devkit setup -Path C:\dev\my-project

# 4. Validate
devkit validate -Path C:\dev\my-project
```

After `setup`, the project root contains:

| Path | Meaning |
|---|---|
| `AGENTS.md` | Generated instructions: core rules plus `.devkit/profile/AGENTS.md` |
| `WORKSPACE_CONTEXT.md` | Generated copy of the configured project context |
| `.opencode/` | Generated OpenCode config, agents and skills |
| `.openclaude/` | Generated OpenClaude config, when enabled |
| `.devkit/.git/` | Project DevKit Git repository |
| `.devkit/.gitignore` | Ignore rules for the DevKit repository |
| `.devkit/generated/` | Generated instructions, task context and tool config |
| `.devkit/skills/<id>/` | Installed catalog skills, ignored and reproducible |
| `.devkit/skills/lock.json` | Pinned skill source and tree hash; review and commit it |
| `.devkit/reports/` | Local reports and the Git audit log |
| `.devkit/state.json` | Setup state and config hash |
| `.devkit/engine/` | Portable engine, only in portable mode |

The parent project excludes `/.devkit` through its local Git exclude file. If
the parent is not a Git repository, DevKit still creates the `.devkit`
repository; the exclude is added when the parent becomes a repository and
`setup` runs again.

When `init` is run with `-PrivateData docs`, the project context is created at
`.devkit/private/context/CONTEXT.md` instead of `.devkit/profile/CONTEXT.md`, and
`instructions.context` points to it. Edit that file before `setup`.

The root links are excluded through the local Git exclude file when the project
is a Git repository. They are never committed.

## Engine modes

`system` is the default. The engine is the installed runtime at
`C:\roms\devkit`, found through the `devkit` command on `PATH`. The project
stores no engine copy.

`portable` is opt-in. It copies the runtime payload and `runtime.json` into
`<project>/.devkit/engine` so the project does not depend on the installed
runtime:

```powershell
devkit init -Path C:\dev\my-project -EngineMode portable
C:\dev\my-project\.devkit\engine\devkit.ps1 setup -Path C:\dev\my-project
```

A portable engine only serves its owner project or a subdirectory of it. A
system runtime serves any project.

Update the system runtime with `roms install devkit` or a newer package. Update
a portable engine from the system runtime:

```powershell
devkit update -Path C:\dev\my-project
```

The update copies the system runtime into the project, runs the new engine's
`setup` and restores the previous engine and config version if setup fails. A
same-version source is a no-op; an older source is refused unless `-Force` is
passed. Do not edit the installed runtime or `.devkit/engine/` by hand.

## Project DevKit repository

`init` and `setup` create and repair `.devkit` as a Git repository. It is
independent of the parent project and of every product repository. It is never
a submodule.

Tracked content:

- `.devkit/config.json`
- `.devkit/profile/`
- `.devkit/private/`
- `.devkit/skills/lock.json`
- `.devkit/reports/*.md`
- `.devkit/.gitignore`

Ignored content:

- `.devkit/engine/`
- `.devkit/generated/`
- `.devkit/mounts/`
- `.devkit/skills/*/`
- `.devkit/private/.staging/`
- `.devkit/state.json`
- `.devkit/config.local.json`
- `.devkit/backups/`
- `.devkit/reports/git.log`

The default agent is `project-devkit`. It owns only the DevKit repository,
collects private project data and creates reports. It is the only agent the
engine preinstalls; add project coding agents under `.devkit/profile/agents/`
when you want one.

DevKit never configures a `.devkit` remote and never pushes implicitly. A
remote you add is respected through the gateway, and an approved
`devkit sync -SyncAction fetch|pull|push` uses only the remotes named on the
command line; commits stay local until you approve a push. History is
rewritten only by an approved `devkit sync -SyncAction rebase
-ConfirmHistoryRewrite`, which replays affected branches onto a new base
under backup refs and never publishes.

All DevKit Git operations go through the gateway:

```powershell
# System runtime
devkit git -Path C:\dev\my-project -GitArgumentsJson '["status"]'

# Portable engine
C:\dev\my-project\.devkit\engine\devkit-git.ps1 --devkit-project C:\dev\my-project status
```

The gateway reads `git.mode` from the config:

- `manual`: reads run, writes are printed for the user to run manually.
- `ask` (default): reads run; every write, remote or destructive action needs
  explicit approval.
- `auto`: routine writes run; remote, destructive, credential, submodule and
  force operations still need approval.

An approval is one action. Rerun the exact command with `-Approve` or
`--devkit-approve` only after the user agrees. Exit code `3` means approval is
required. Exit code `4` means the gateway denied the command.

## Plain folder

A plain folder still needs Git because `.devkit` is a Git repository:

```powershell
New-Item -ItemType Directory C:\dev\notes
devkit init -Path C:\dev\notes -WorkspaceKind plain
devkit setup -Path C:\dev\notes
devkit validate -Path C:\dev\notes
```

With a portable engine, replace `devkit` with
`C:\dev\notes\.devkit\engine\devkit.ps1`.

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

The project DevKit agent must not operate on these repositories. Product Git
commands belong to the user or to a project coding agent added under
`.devkit/profile/agents/`, not to the DevKit gateway.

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

- Private docs are linked into the workspace and excluded from product Git.
  Their source under `.devkit/private/` is tracked by the DevKit repository.
- Datasets are external read-only mounts. DevKit does not copy them.
- Secrets are environment-variable names only. DevKit never stores values.

To move other project data into the private store and link the original path
back, use `devkit private collect`. A file becomes a file link; a directory
becomes one entry-folder junction. See `docs/PRIVATE-DATA.md` for the state
model, size caps and prune/restore rules.

## Private-data inventory

`init` creates `.devkit/private/manifest.json` with schema 3. Setup refreshes
its unified inventory of private tracked inputs and local-only metadata. After
adding private documents, local tool config or collected data, run:

```powershell
devkit inventory -Path C:\dev\my-project -InventoryAction scan
devkit inventory -Path C:\dev\my-project -InventoryAction status
devkit inventory -Path C:\dev\my-project -InventoryAction verify
devkit inventory -Path C:\dev\my-project -InventoryAction register `
  -InventoryPath notes/custom.md -InventoryTracking product-excluded
```

`scan` updates the manifest without committing it. `status` reports drift and
`verify` performs the strict check. Development documents such as `ROADMAP.md`,
`TODO.md`, `TASK.md`, `AGENT.md` and the docs-manager `_PLAN.md` are included;
technical specs such as `TASK_LIFECYCLE.md` are not personal task notes. See
`docs/INVENTORY.md` for all classes and content-review rules.

## Skills

`setup` installs every `mandatory` skill in the engine's
`templates/skills/catalog.json`. Each entry pins a Git source and a full
40-character commit SHA; an entry with `"release": "latest-stable"` instead
resolves the highest stable release tag of that source at install time and on
later `setup` runs, and falls back to the pinned SHA when the source has no
stable release tag. Installed content lives in `.devkit/skills/<id>/` and
is ignored by the DevKit repository.

```powershell
devkit skills list   -Path C:\dev\my-project
devkit skills add    -Path C:\dev\my-project -SkillId <id>
devkit skills remove -Path C:\dev\my-project -SkillId <id>
devkit skills status -Path C:\dev\my-project
```

`skills/lock.json` records the source, ref and tree hash. It is not committed
automatically; review it and commit it through the gateway. User-managed
extension files under a skill's `extensions/` directory survive a reinstall.

`project-devkit` applies `git.mode` to `devkit skills add/remove` and
`devkit update`, just like other DevKit state changes. Those commands take no
`-Approve` flag.

## Reports

Reports always start as local files in `.devkit/reports/`:

```powershell
devkit report -Path C:\dev\my-project `
  -ReportKind capability-gap -ReportCommand git -ReportExitCode 4 `
  -ReportReasonCode option-denied -ReportCounts checks=1
```

A report contains only engine metadata, command tokens, exit codes, reason codes
and numeric counts. It contains no project path, project name, repository name,
file path, URL, credential, file content or free-form text.

`init` copies the packaged issue URL from `runtime.json` into
`maintainer.reportRemote`. `report send -SendTarget remote -Approve` posts the
sanitized issue with `gh issue create` when the target is still the packaged
default, `gh` is installed and authenticated, and the report passes
sanitization. An overridden target, a missing `gh` or a failed `gh` call
prepares `<report>.issue.md` and prints the URL for manual submission. Without
`-Approve`, no network call is made.

The local send target is `maintainer.reportTarget`, or
`<maintainer.coreRepository>/reports/inbox` when no local target is set. A local
send requires `-Approve`, copies the report and verifies the SHA-256 hash.

Creating a report is always local. Sending it is a separate user decision.

## OpenCode and OpenClaude

OpenCode is enabled by default. Disable it with `-NoOpenCode` at init time, or
set `"tools": { "opencode": false }` in the config.

OpenClaude is disabled by default. Enable it with `-OpenClaude`, or set
`"tools": { "openclaude": true }` in the config.

Both tools read the same generated `AGENTS.md` and repository profiles. The
default agent is `project-devkit`, the only agent the engine preinstalls. The
agent definitions are engine templates; project-specific agents and
skills can be added under `.devkit/profile/agents/` and
`.devkit/profile/skills/`. Both generated trees link installed skills and
project-authored skills. Do not add files directly under `.opencode/` or
`.openclaude/`: `setup` regenerates those directories.

Always-loaded context is the generated `AGENTS.md` and the selected agent
definition. `project-devkit` routes Git, private-data, report and setup work to
`.devkit/generated/agents/project-devkit/` and reads only the file for the
current task. The `Static` suite enforces the prompt size budget and router
completeness; see `docs/ARCHITECTURE.md`.
