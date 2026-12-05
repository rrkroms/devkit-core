# Troubleshooting

## `devkit` is not recognized

In vendored mode, run the engine from the project:

```powershell
C:\dev\my-project\.devkit\engine\devkit.ps1 version
```

In global mode, run the bootstrap installer with `-AddToPath`, then restart the
terminal:

```powershell
C:\tools\devkit-core\bootstrap\Install-DevKit.ps1 -AddToPath
```

## PowerShell blocks the script

Run the script with a process-scoped execution policy:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\devkit.ps1 version
```

Do not change the machine-wide policy just to run DevKit.

## File symlinks are unavailable

This is a warning, not a failure. DevKit copies generated files when it cannot
create a file symlink. `validate` accepts a byte-identical copy.

To enable symlinks, turn on Windows Developer Mode or run from an elevated
shell. Directory links use a junction when symlinks are unavailable, so
`.opencode/` and `.openclaude/` still work without Developer Mode.

## `setup` refuses an existing path

DevKit does not overwrite a regular file or directory by default:

```text
Existing path 'C:\dev\my-project\AGENTS.md' is not a link. Rerun with -Force...
```

Inspect the path first. If it is safe to replace, run:

```powershell
devkit.ps1 setup -Path C:\dev\my-project -Force
```

The old path is copied to `%USERPROFILE%\.devkit\backups\<timestamp>-<id>`.
Set the `DEVKIT_BACKUP_ROOT` environment variable to use a different backup
root. For links, the backup records the link path and target in `links.txt`.

## Config expects a different engine version

```text
Config expects engine 0.1.0, but the installed engine is 0.2.0.
```

Either update `engine.version` in `.devkit/config.json` or install the expected
engine. In vendored mode, rerun `init -Force` with the matching engine. Do not
hand-edit the installed engine version.

## `validate` says the config changed

```text
Config, profile or engine changed since the last setup. Run devkit setup.
```

Run `setup` to regenerate the layer and refresh the hash. This is expected after
editing the config, the profile or the context.

## Files added to `.opencode` or `.openclaude` disappeared

Those directories are generated output. `setup` removes and rebuilds them, so
direct edits are lost. Add agents under `.devkit/profile/agents/` and skills
under `.devkit/profile/skills/` instead; `setup` links them into both tool
directories.

## Repository profile is missing

Each configured repository needs a profile at
`.devkit/profile/repos/<repository-id>/AGENTS.md`. Create it, or set the
repository `profile` field to another path. A repository with no profile and no
explicit `profile` field is skipped with a warning; a missing explicit profile
is an error.

## Repository is not a Git repository

`kind: "git"` requires the path to be the root of a Git repository. For a plain
directory, use `kind: "directory"`.

## Submodule is not initialized

```text
Submodule 'api' is not initialized at its pinned commit
```

Initialize the submodule explicitly:

```powershell
git -C C:\dev\my-project submodule update --init --recursive
```

DevKit does not move pins and does not run `git submodule update --remote`.

## Git is not found

Plain folders work without Git. Git repositories, multi-repository workspaces
and superprojects require Git in `PATH`. Install Git and reopen the terminal.

## Private docs source is missing

When `privateData.docs.required` is `false`, setup and validation warn and
continue. When it is `true`, they fail. Create the source directory or set
`required` to `false`.

## Private dataset source is missing

Datasets default to `required: true`. Set `required` to `false` for a dataset
that is not always mounted, or fix the source path.

## `validate` says a managed path is tracked

A path that DevKit manages is already tracked by Git. Remove it from the index
only after confirming the file is not real project content:

```powershell
git -C C:\dev\my-project rm --cached AGENTS.md
```

Never remove a tracked source file just to make validation pass.

## Broken links after moving the project

Absolute link targets break when the project or engine moves. Rerun:

```powershell
C:\dev\my-project\.devkit\engine\devkit.ps1 setup -Path C:\dev\my-project -Force
```

DevKit backs up the broken link before replacing it.

## Restore a backup

Backups are directories under `%USERPROFILE%\.devkit\backups`. Each contains the
replaced file or directory, or a `links.txt` describing the replaced link.
Copy the backup back to its original path, then rerun `setup`.

## Doctor fails on directory links

Directory links are required for `.opencode/` and `.openclaude/`. A junction
normally works without administrator rights. If both a symbolic link and a
junction fail, the filesystem does not support reparse points, or a security
policy blocks them. Move the project to a local NTFS volume and retry.
