# Commands

All commands are available from `devkit.ps1`. In vendored mode use
`<project>\.devkit\engine\devkit.ps1`; in global mode use `devkit` after the
bootstrap shim is on `PATH`.

```powershell
devkit.ps1 <command> -Path <project> [options]
```

## `init`

Creates `.devkit/config.json`, the project profile, the project context and the
vendored engine. It does not generate the agent layer.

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
| `-Force` | off | Replace an existing config and vendored engine |

`init` refuses to overwrite an existing config or engine without `-Force`. It
creates the project directory when it does not exist. When the project is a Git
repository, it adds the managed `.devkit/` paths to `.git/info/exclude`.

## `setup`

Reads the config and profile, generates the agent layer and creates the links.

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
private data and state hash.

```powershell
devkit.ps1 validate -Path C:\dev\my-project
```

Validation fails when:

- The config is invalid or the engine version differs.
- A generated file is missing or a link points to the wrong target.
- A generated OpenCode config is missing the default agent, the `.env` deny or
  the private-data permission rules.
- A managed path is tracked by Git or is not excluded locally.
- A configured `link` folder source or `manage` target is missing when it is
  required, or a link points to the wrong target.
- A configured private path is missing when it is required.
- The config, profile, context or engine changed since the last `setup`.

Exit code is `0` on success and `1` on failure.

## `doctor`

Checks the host and, when initialized, the project:

```powershell
devkit.ps1 doctor -Path C:\dev\my-project
```

It reports the PowerShell version, Git, file-link support, directory-link
support, config validity, engine version and workspace root. Missing Git and
missing file symlinks are warnings; missing directory links are a failure.

## `version`

Prints the engine version from `VERSION`.

## Exit codes

| Code | Meaning |
|---|---|
| `0` | Success |
| `1` | A command failed; the error message is printed with `FAIL` |

## Typical workflow

```powershell
devkit.ps1 init -Path C:\dev\my-project
# edit .devkit/config.json and .devkit/profile/AGENTS.md
devkit.ps1 setup -Path C:\dev\my-project
devkit.ps1 validate -Path C:\dev\my-project
```

After changing the config, profile, context or engine version, run `setup` and
then `validate`.
