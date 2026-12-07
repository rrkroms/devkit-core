# Commands

All commands are available from `devkit.ps1`. In vendored mode use
`<project>\.devkit\engine\devkit.ps1`; in global mode use `devkit` after the
bootstrap shim is on `PATH`.

```powershell
devkit.ps1 <command> -Path <project> [options]
```

## `init`

Creates `.devkit/config.json`, the project profile, the project context, the
vendored engine and the project DevKit Git repository. It does not generate the
agent layer.

```powershell
devkit.ps1 init -Path C:\dev\my-project
```

| Option | Default | Meaning |
|---|---|---|
| `-ProjectId` | folder name, normalized | Lowercase kebab-case project id |
| `-ProjectName` | folder name | Display name |
| `-WorkspaceKind` | `plain` | `plain`, `multi-repo`, `superproject` or `mixed` |
| `-EngineMode` | `vendored` | `vendored` or `global` |
| `-PrivateData` | `none` | Comma-separated `docs`, `datasets`, `secrets` or `none` |
| `-NoOpenCode` | off | Do not enable OpenCode in the config |
| `-OpenClaude` | off | Enable OpenClaude in the config |
| `-CoreRepository` | recorded automatically | Override the `devkit-core` checkout recorded for reports |
| `-ReportRemote` | empty | Record the `devkit-core` issue URL for remote report preparation |
| `-Force` | off | Replace an existing config, engine and DevKit repository content |

`init` refuses to overwrite an existing config or engine without `-Force`. It
creates the project directory when it does not exist. Git is required.

`init` also:

- Creates `.devkit` as a Git repository with `.gitignore`.
- Sets local `user.name` and `user.email` only when the repository has none.
- Creates the initial commit when `git.initialCommit` is `true` (default).
- Records `maintainer.coreRepository`, `maintainer.reportTarget` and
  `maintainer.reportRemote`.
- Adds `/.devkit` to the parent repository's `.git/info/exclude` when the parent
  is a Git repository.

## `setup`

Reads the config and profile, generates the agent layer, creates the links and
repairs the project DevKit repository.

```powershell
devkit.ps1 setup -Path C:\dev\my-project
```

| Option | Default | Meaning |
|---|---|---|
| `-Config` | `.devkit/config.json` | Alternate config path |
| `-Force` | off | Replace existing non-link paths after backup |
| `-DryRun` | off | Print the plan without changing files |
| `-SkipValidate` | off | Do not validate after setup |

`setup` is idempotent. Existing links that already point to the generated
target are left unchanged. An existing regular file or directory is replaced
only with `-Force`, and the old path is copied to
`%USERPROFILE%\.devkit\backups\<timestamp>-<id>` first. Set the
`DEVKIT_BACKUP_ROOT` environment variable to use a different backup root. Links
are recorded as a path and target in `links.txt` in the backup directory.

`setup` creates the DevKit repository when it is missing, restores the required
`.gitignore` entries, and creates the initial commit when
`git.initialCommit` is `true` and the repository has no commit yet.

Generated output:

```text
.devkit/generated/
├── AGENTS.md
├── WORKSPACE_CONTEXT.md        (when the context file exists)
├── secrets.example.env         (when secrets are configured)
├── opencode/
│   ├── opencode.json
│   ├── agents/
│   └── skills/
└── openclaude/
    ├── agents/
    ├── skills/
    └── settings.routing.example.json
```

The OpenCode config selects `project-devkit` as `default_agent`. Both tool
directories contain `project-devkit` and `project-coder`.

Workspace links:

```text
AGENTS.md              -> .devkit/generated/AGENTS.md
WORKSPACE_CONTEXT.md   -> .devkit/generated/WORKSPACE_CONTEXT.md
.opencode              -> .devkit/generated/opencode
.openclaude            -> .devkit/generated/openclaude
```

Each configured repository gets `AGENTS.md` -> its profile.

Each configured `link` folder gets a live link at its target. A folder link is
not a copy: files and subfolders created inside the target are immediately
visible in the source. A `manage` folder is checked in place and is not linked.
When `exclude` is true, the target is added to the nearest Git repository's
local `.git/info/exclude`.

## `validate`

Checks the config, engine version, generated files, links, Git excludes, folders,
private data, the project DevKit repository and the state hash.

```powershell
devkit.ps1 validate -Path C:\dev\my-project
```

Validation fails when:

- The config is invalid or the engine version differs.
- A generated file is missing or a link points to the wrong target.
- A generated OpenCode config is missing the default agent, the `.env` deny or
  the private-data permission rules.
- A managed path is tracked by Git or is not excluded locally.
- The project DevKit repository is missing, invalid or tracks an ignored path.
- A required `.devkit/.gitignore` entry is missing.
- A configured `link` folder source or `manage` target is missing when it is
  required, or a link points to the wrong target.
- A configured private path is missing when it is required.
- The config, profile, context or engine changed since the last `setup`.

A DevKit repository with uncommitted changes is a warning, not a validation
failure. Exit code is `0` on success and `1` on failure.

## `doctor`

Checks the host and, when initialized, the project:

```powershell
devkit.ps1 doctor -Path C:\dev\my-project
```

It reports the PowerShell version, Git, file-link support, directory-link
support, config validity, engine version, workspace root, DevKit repository
state and whether the recorded maintainer core repository and report target
exist. A missing maintainer path is a warning, not a failure. Missing Git and
missing file symlinks are warnings only when the project is not initialized; Git
is otherwise required. Missing directory links are a failure.

## `git`

Runs a Git command against the project DevKit repository at `.devkit`. The
gateway never operates on a product repository and never leaves `.devkit`.

```powershell
devkit.ps1 git -Path C:\dev\my-project -GitArgumentsJson '["status"]'
devkit.ps1 git -Path C:\dev\my-project -GitArgumentsJson '["add", "private/report.pdf"]'
devkit.ps1 git -Path C:\dev\my-project -GitArgumentsJson '["commit", "-m", "Add report"]' -Approve
```

| Option | Default | Meaning |
|---|---|---|
| `-GitArgumentsJson` | `["status"]` | JSON array of Git arguments |
| `-Approve` | off | Approve one scoped write for this invocation |

For direct Git-style arguments, use `devkit-git.ps1`:

```powershell
devkit-git.ps1 --devkit-project C:\dev\my-project status
devkit-git.ps1 --devkit-project C:\dev\my-project --devkit-approve commit -m "Add report"
```

`git.mode` controls the gateway:

| Mode | Reads | Routine writes | Remote, destructive, credential, submodule and force actions |
|---|---|---|---|
| `manual` | run | printed for the user to run | printed for the user to run |
| `ask` | run | require approval | require approval |
| `auto` | run | run | require approval |

The gateway always:

- Clears inherited `GIT_*` environment overrides.
- Disables hooks, external diff, textconv, pager, GPG signing and fsmonitor.
- Rejects `-C`, `--git-dir`, global Git options, aliases and submodules.
- Rejects remote URLs containing credentials and `ext::` or `fd::` transports.
- Rejects editor-driven, interactive, force and hook-bypass options.
- Allows only local Git config reads with `--local`.
- Writes an audit record to `.devkit/reports/git.log`.
- Writes a sanitized capability report on a denial when
  `git.onLimit` is `report`.

Exit code `3` means approval is required. Exit code `4` means the gateway
denied the command. Rerun with `-Approve` or `--devkit-approve` only after the
user agrees to the exact action.

## `private`

Moves project data into the DevKit repository with a copy, hash, commit and
separate deletion. The manifest is `.devkit/private/manifest.json`.

```powershell
devkit.ps1 private -Path C:\dev\my-project -PrivateAction collect `
  -PrivateSource notes/research.md -Approve
devkit.ps1 private -Path C:\dev\my-project -PrivateAction verify
devkit.ps1 private -Path C:\dev\my-project -PrivateAction prune `
  -PrivateId <id> -Approve
devkit.ps1 private -Path C:\dev\my-project -PrivateAction restore `
  -PrivateId <id> -Approve
devkit.ps1 private -Path C:\dev\my-project -PrivateAction list
```

| Option | Default | Meaning |
|---|---|---|
| `-PrivateAction` | `list` | `collect`, `verify`, `prune`, `restore` or `list` |
| `-PrivateSource` | empty | File or directory inside the project |
| `-PrivateDestination` | `collected/<name>` | Relative destination under `.devkit/private` |
| `-PrivateId` | empty | Manifest entry id for `verify`, `prune` or `restore` |
| `-PrivateAll` | off | Select every collected entry for `prune` |
| `-Approve` | off | Approve the copy commit, prune or restore |

`collect` refuses tracked files, dirty files, path escapes outside the project
or `.devkit/private`, links, `.git` metadata, `.devkit` content and known secret
file names such as `.env`, private keys and credential stores. It copies into a
staging directory, compares SHA-256 hashes, writes the manifest, commits through
the gateway and leaves the original in place.

`prune` requires `-Approve`. It re-hashes the committed copy, verifies that Git
tracks it and it is clean, re-hashes the source, then deletes the source. It
refuses to delete a changed, tracked or dirty source.

`restore` copies a pruned entry back and refuses to overwrite an existing source.
`verify` checks every manifest entry or one `-PrivateId`.

## `report`

Writes a sanitized local report for the `devkit-core` maintainer, lists local
reports, or prepares an approved send.

```powershell
devkit.ps1 report -Path C:\dev\my-project -ReportKind capability-gap `
  -ReportCommand git -ReportExitCode 4 -ReportReasonCode option-denied `
  -ReportCounts checks=1
devkit.ps1 report -Path C:\dev\my-project -ReportAction list
devkit.ps1 report -Path C:\dev\my-project -ReportAction send `
  -ReportPath C:\dev\my-project\.devkit\reports\<report>.md `
  -SendTarget local -Approve
```

| Option | Default | Meaning |
|---|---|---|
| `-ReportAction` | `write` | `write`, `send` or `list` |
| `-ReportPath` | empty | Local report file for `send` |
| `-SendTarget` | `local` | `local` or `remote` |
| `-ReportKind` | `agent-failure` | `agent-failure`, `capability-gap`, `setup-failure`, `validation-failure`, `test-failure` or `other` |
| `-ReportCommand` | empty | Lowercase command token such as `validate` or `git` |
| `-ReportExitCode` | `0` | Exit code to record |
| `-ReportReasonCode` | empty | Lowercase reason token such as `config-missing` |
| `-ReportCounts` | empty | Comma-separated numeric counts such as `checks=143,failures=2` |

Reports are written to `.devkit/reports/` and are tracked by the DevKit
repository. They contain only:

- Schema, kind, timestamp and engine version.
- Command token and exit code.
- Reason code.
- Numeric counts.

Anything that does not match a lowercase token or `key=number` is replaced with
`unsupported`. Reports never contain project paths, project or repository names,
file paths, URLs, credentials, file contents or free-form text.

Creating a report is local only. Sending it is a separate user decision and
requires `-Approve`. Both targets are always available when configured:

- `local` copies the report to `maintainer.reportTarget`, or to
  `<maintainer.coreRepository>/reports/inbox` when no local target is set. It
  verifies the SHA-256 hash and refuses to overwrite a different report.
- `remote` uses `maintainer.reportRemote`, or an `http(s)`
  `maintainer.reportTarget`. It writes a sanitized `.issue.md` body next to the
  local report and prints the URL. It never posts or uploads.

If no target is configured, the project DevKit agent asks the user for the
`devkit-core` checkout path or issue URL and saves it in the config.

## `version`

Prints the engine version from `VERSION`.

## Exit codes

| Code | Meaning |
|---|---|
| `0` | Success |
| `1` | A command failed; the error message is printed with `FAIL` |
| `3` | The Git gateway requires explicit approval |
| `4` | The Git gateway denied the command |

## Typical workflow

```powershell
devkit.ps1 init -Path C:\dev\my-project
# edit .devkit/config.json and .devkit/profile/AGENTS.md
devkit.ps1 setup -Path C:\dev\my-project
devkit.ps1 validate -Path C:\dev\my-project
devkit.ps1 git -Path C:\dev\my-project -GitArgumentsJson '["status"]'
```

After changing the config, profile, context or engine version, run `setup` and
then `validate`.
