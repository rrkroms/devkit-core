# DevKit Core

Universal, project-local DevKit engine. One toolkit, one `.devkit/` instance per
project, no central project registry. DevKit ships as a ROMS runtime package;
the installed runtime is the default and a project may opt into a portable copy.

## What it does

- Installs as the RMS package `devkit` from `devkit-<version>.rms`.
- Creates a project-local `.devkit/` workspace and its standalone Git repository.
- Uses the installed system runtime by default. `portable` copies the runtime
  into `.devkit/engine/` for a self-contained project.
- Generates `AGENTS.md`, `.opencode/` and `.openclaude/` links from a small
  project config.
- Generates a default `project-devkit` agent that owns only the `.devkit`
  repository. Its always-loaded prompt stays lean; Git, private-data, inventory,
  sync, report and setup procedures are generated task context and loaded on demand.
- Supports plain folders, independent Git repositories, mixed workspaces and
  Git superprojects with one shared `.devkit` store per project root.
- Links external files and folders into the workspace with live links.
- Handles private docs, external datasets and secret references without storing
  secret values.
- Collects private project data by moving it into `.devkit/private` and linking
  the original path back: a file link for a file, one entry-folder junction for
  a directory. Destructive prune and restore stay separate approved actions.
- Maintains a schema 3 private-data inventory and read-only workspace sync
  status. Approved adoption records private checkpoints, explicitly scoped,
  approved reset or uncommit restores recorded targets with local preservation
  and rollback, and approved coordinated merges and cherry-picks apply local
  source commits with fail-closed conflict recovery. An approved, explicitly
  confirmed `rebase` replays affected branches onto a new base under backup
  refs and is the only history-rewriting action.
- Installs catalogued skills from Git at pinned full commit SHAs into
  `.devkit/skills` and records them in `skills/lock.json`.
- Validates links, folder targets, Git excludes, the project DevKit repository
  and private-data rules.
- Routes every `.devkit` Git operation through a scoped gateway with `manual`,
  `ask` and `auto` modes.
- Creates sanitized local reports and, with `-Approve`, posts them to the
  `devkit-core` GitHub issue tracker when the default target is used and `gh` is
  available. An overridden target stays prepare-only.

Git is required for every project, including plain folders, because `.devkit/`
is always a Git repository.

## Install

```powershell
roms install .\build\devkit-<version>.rms
devkit version
```

The package installs to `C:\roms\devkit` and creates the `devkit` shim under
`C:\roms\bin`. The package name is `devkit` and the shim priority is
100. There are no hooks, environment variables or post-install scripts.

A core checkout is not a runtime. Runtime commands are refused from the
authoring checkout; build and extract the package, or use an installed runtime.

## Quick start

```powershell
devkit init -Path C:\dev\my-project -WorkspaceKind plain
# Edit C:\dev\my-project\.devkit\config.json and .devkit\profile\AGENTS.md
devkit setup -Path C:\dev\my-project
devkit validate -Path C:\dev\my-project
```

`init` writes a schema 2 `.devkit/config.json`, the project profile and the
initial `.devkit` Git commit. It records the installed runtime as the engine
when `-EngineMode portable` is not requested. The parent project excludes
`/.devkit` through `.git/info/exclude`. Edit the config, then run `setup`.

## Documentation

- [Getting started](docs/GETTING-STARTED.md)
- [Commands](docs/COMMANDS.md)
- [Configuration](docs/CONFIGURATION.md)
- [Architecture](docs/ARCHITECTURE.md)
- [Private data](docs/PRIVATE-DATA.md)
- [Inventory](docs/INVENTORY.md)
- [Troubleshooting](docs/TROUBLESHOOTING.md)

## Commands

| Command | Purpose |
|---|---|
| `devkit init` | Create `.devkit/config.json`, the profile, the engine selection and the DevKit Git repository |
| `devkit setup` | Generate `AGENTS.md`, task context, OpenCode/OpenClaude config and links; install mandatory skills; repair the DevKit repository |
| `devkit validate` | Check links, generated config, excludes, the DevKit repository and private data; exit `2` on failure |
| `devkit doctor` | Check PowerShell, Git, link support, runtime identity and the DevKit repository |
| `devkit git` | Run a policy-checked Git command against `.devkit` |
| `devkit private` | Collect, verify, prune, restore or list private project data |
| `devkit inventory` | Scan, list, check or explicitly register private and local-only inventory entries |
| `devkit sync` | Inspect workspace state, adopt a checkpoint, run an approved scoped reset/uncommit, create approved selective commits, create and switch approved local branches, apply approved coordinated merges and cherry-picks, run approved coordinated fetch, pull and push to explicitly named remotes, or run an approved confirmed rebase onto a new base |
| `devkit skills` | List, add, remove or check catalogued skills |
| `devkit update` | Update a portable engine from the system runtime |
| `devkit report` | Write, list or send a sanitized maintainer report |
| `devkit version` | Print the runtime version |

## Engine modes

`system` is the default. The engine is the installed runtime at
`C:\roms\devkit`, found through the `devkit` command on `PATH`. The project
stores no engine copy and updates with `roms install devkit`.

`portable` is opt-in. `init -EngineMode portable` copies the runtime payload and
`runtime.json` into `<project>/.devkit/engine`. The project then runs its own
`devkit.ps1` or `devkit.cmd` and updates with:

```powershell
devkit update -Path C:\dev\my-project
```

The update stages `.devkit/engine.new`, runs the new engine's setup and restores
the previous engine and config version if setup fails. A same-version source is
a no-op; an older source is refused unless `-Force` is passed. A portable engine
only serves its owner project or a subdirectory of it.

## Skills

`templates/skills/catalog.json` pins each skill repository and full commit SHA.
`setup` installs the mandatory skills. The commands are:

```powershell
devkit skills list   -Path C:\dev\my-project
devkit skills add    -Path C:\dev\my-project -SkillId <id>
devkit skills remove -Path C:\dev\my-project -SkillId <id>
devkit skills status -Path C:\dev\my-project
```

Installed content lives in `.devkit/skills/<id>/` and is ignored by the
`.devkit` repository. `skills/lock.json` records the source, ref and tree hash
and is committed only after the user reviews it. User-managed extension files
under a skill's `extensions/` directory are preserved.

## Project DevKit repository

`.devkit/` is its own Git repository. It is not a submodule and is never tracked
by a product repository. It tracks the config, profile, private data, local
reports, `skills/lock.json` and its own `.gitignore`. It ignores the engine,
generated files, mounts, sync staging, installed skill content, state and the
local `config.local.json` scratch file.

DevKit never configures a remote and never pushes. User-managed remotes are
respected through the gateway.

All Git operations go through the gateway:

```powershell
# System runtime
devkit git -Path C:\dev\my-project -GitArgumentsJson '["status"]'

# Portable engine
C:\dev\my-project\.devkit\engine\devkit-git.ps1 --devkit-project C:\dev\my-project status
```

`git.mode` controls what runs automatically:

| Mode | Behaviour |
|---|---|
| `manual` | Reads run; writes are printed for the user to run manually |
| `ask` | Reads run; every write, remote or destructive action needs approval |
| `auto` | Routine writes run; remote, destructive, credential, submodule and force operations still need approval |

Exit code `3` means approval is required. Exit code `4` means the gateway denied
the command. Never bypass a denial.

## Reports

Reports are sanitized local files in `.devkit/reports/`. The default remote
target is the `devkit-core` issue tracker, recorded in `runtime.json` at build
time and copied to `maintainer.reportRemote` by `init`.

`report send -SendTarget remote -Approve` posts with `gh issue create` when the
target is still the packaged default, `gh` is installed and authenticated, and
the report passes the sanitization check. An overridden target or a missing or
failing `gh` writes the `.issue.md` body and prints the URL for manual
submission. Without `-Approve`, no network call is made.

## Repository layout

```text
devkit-core/
├── devkit.ps1          # CLI entry point
├── devkit-git.ps1      # scoped Git gateway wrapper
├── src/                # engine module, commands, libraries
│   └── Core/           # build and package tooling; never packaged
├── templates/          # scaffold, agents, task context, tool config, skill catalog
├── build/              # generated .rms packages, ignored
├── examples/           # example project configs
├── docs/               # user documentation
├── plan/               # internal plans
└── tests/              # disposable tests
```

## Development

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File src\Core\Build-Package.ps1
pwsh -NoProfile -ExecutionPolicy Bypass -File tests\Test-DevKitCore.ps1 -Suite Static
pwsh -NoProfile -ExecutionPolicy Bypass -File tests\Test-DevKitCore.ps1 -Suite All
```

Use the suite that matches the change while iterating; `Static` covers help,
agent templates, docs and examples. Run `All` before a commit or release. The
test suite builds the real `.rms`, extracts it, sets `DEVKIT_RUNTIME_ROOT`, and
runs the extracted runtime. It uses temporary fixtures and local bare Git
repositories and makes no network calls. See `tests/README.md` for the suite
table.

## Safety

- The engine never stores a list of projects.
- It never stores secret values; only environment variable names.
- It never adds private path rules to a tracked `.gitignore`; it uses
  `.git/info/exclude`.
- It never operates on a product repository through the DevKit Git gateway.
- Status, adoption, approved selective commits and approved branch switches
  write only approved private sync metadata and selected local branch refs of an
  approved operation; branch create writes no metadata. Approved scoped
  reset/uncommit and branch switches move only the named local branch refs after
  local preservation or preflight checks, and approved merges and cherry-picks
  move only affected branch refs through Git's own merge machinery. Approved
  `fetch` updates only remote-tracking refs; approved `pull` fetches and then
  applies the mapped merge; approved `push` publishes working branches before
  `refs/devkit-sync/state` without force. These remote actions use only
  explicitly named configured remotes, show redacted URLs, never store
  credentials and never roll back successful remote updates. Approved
  `rebase` rewrites local history only after `-ConfirmHistoryRewrite`, under
  backup refs, and never publishes or force-pushes. None of these actions
  delete unrelated branches or align submodule pins implicitly.
- It refuses to replace tracked paths.
- It backs up existing paths under the project's `.devkit/backups/` before
  `-Force` replacement.
- It creates sanitized reports without project paths, names, URLs, secrets or
  file contents.
- It never executes uploaded content or project binaries.
