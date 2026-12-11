# 003 - Runtime package, system install and project isolation

> Status: Approved - runtime/package model and agent surfaces
> Release: none - DevKit is alpha; only the owner sets `VERSION` and creates tags
> Supersedes: plan 002 phase 5 (vendored skill template). Plan 002 phases 6-8 are
> renumbered to phases 6-8 of this plan; the commit-message standard and the F1-F8
> skill fixes from plan 002 remain in force.

## 1. Problem

The current model has three separate engines and no single artifact:

- a global engine under `%USERPROFILE%\.devkit\engine` (`DEVKIT_HOME`);
- a vendored copy under `<project>/.devkit/engine` (`engine.mode = vendored`);
- the authoring checkout, which can also run runtime commands.

The same payload list exists in at least three places, skills are copied into
`templates/skills`, private data is copied without a link, and there is no way to
update a project engine. This plan replaces that with one RMS package, one runtime,
and one project state.

## 2. Terms

| Term | Meaning |
|---|---|
| **Core checkout** | The `devkit-core` Git repository. Authoring, building, catalog and tests. Never a runtime. |
| **Runtime package** | The `devkit-<version>.rms` artifact, installed by `roms` to `C:\roms\devkit`. |
| **System runtime** | The installed package, invoked through `C:\roms\bin\devkit.cmd`. Default for a project. |
| **Portable runtime** | A payload copy under `<project>/.devkit/engine`, created only by `devkit init -EngineMode portable`. |
| **Project state** | `<project>/.devkit`, a nested Git repository owned by the project. Config, profile, private data, skills lock, reports. |
| **Generated state** | `<project>/.devkit/generated`, rebuilt by `setup`; never edited, never committed. |

## 3. Ownership boundaries

| Area | Core checkout | Runtime package | Project state |
|---|---|---|---|
| Purpose | author, build, test | execute commands | hold data |
| Git | its own repository | none | its own nested repository |
| Runtime commands | refused | allowed | none |
| Build/package commands | allowed | absent | none |
| Skills catalog | source of truth | shipped copy | installed copies + lock |
| Private data | never | never | manifest + store + links |
| Network | Git remotes for build/catalog | Git for skill install | none |
| Deleted safely | yes | reinstall with `roms` | no; back up first |

## 4. Final structures

### 4.1 Core checkout

```text
devkit-core/
├── .git/
├── .gitattributes
├── .gitignore
├── .opencode/                     authoring agent config only
├── build/                         generated staging and .rms (ignored)
├── docs/                          documentation only, not shipped
├── examples/                      examples only, not shipped
├── plan/                          plans only, not shipped
├── src/
│   ├── Core/                      core-only, never shipped
│   │   ├── Build-Package.ps1
│   │   └── SkillCatalog.ps1
│   ├── Lib/                       shared, shipped
│   │   ├── Config.ps1
│   │   ├── Generator.ps1
│   │   ├── GitExclude.ps1
│   │   ├── Links.ps1
│   │   ├── Paths.ps1
│   │   ├── Payload.ps1            new
│   │   ├── PrivateData.ps1
│   │   ├── ProjectGit.ps1
│   │   ├── Reports.ps1
│   │   ├── Skills.ps1             new
│   │   ├── Update.ps1             new
│   │   └── Workspace.ps1
│   ├── Commands/                  shipped
│   │   ├── Get-DevKitDoctor.ps1
│   │   ├── Initialize-DevKitProject.ps1
│   │   ├── Invoke-DevKitSetup.ps1
│   │   ├── Invoke-DevKitValidation.ps1   renamed from Test-DevKitProject.ps1
│   │   ├── Invoke-DevKitUpdate.ps1       new
│   │   └── Invoke-DevKitSkills.ps1       new
│   ├── DevKit.psd1
│   └── DevKit.psm1
├── templates/
│   ├── AGENTS.core.md
│   ├── agents/
│   ├── openclaude/
│   ├── opencode/
│   ├── project/.devkit/profile/AGENTS.md
│   ├── project/.devkit/profile/CONTEXT.md
│   └── skills/catalog.json        new; no vendored skill content
├── tests/
│   └── Test-DevKitCore.ps1
├── devkit.cmd                     new
├── devkit.ps1
├── devkit-git.ps1
├── VERSION
├── README.md
└── CHANGELOG.md
```

`bootstrap/` is deleted. `%USERPROFILE%\.devkit` is not used.

### 4.2 Installed runtime

```text
C:\roms\devkit\
├── devkit.cmd                     entry point (manifest executable)
├── devkit.ps1
├── devkit-git.ps1
├── VERSION
├── runtime.json                   generated file list
├── roms_package.json              generated manifest
├── src/
│   ├── DevKit.psd1
│   ├── DevKit.psm1
│   ├── Lib/*.ps1
│   └── Commands/*.ps1
└── templates/
    ├── AGENTS.core.md
    ├── agents/*.md
    ├── openclaude/*
    ├── opencode/*
    ├── project/.devkit/profile/AGENTS.md
    ├── project/.devkit/profile/CONTEXT.md
    └── skills/catalog.json
```

Not present: `docs/`, `tests/`, `plan/`, `examples/`, `bootstrap/`, `build/`,
`src/Core/`, `.git*`, `README.md`, `CHANGELOG.md`.

The shim `C:\roms\bin\devkit.cmd` is created by the ROMS installer from
`commandName` and `executable`; the package never writes to `C:\roms\bin`.

### 4.3 Project state

One `.devkit` store per project root. Git topology never adds a second store:
`workspace.kind` and `repositories[]` describe child repositories, and all DevKit
state stays in the root `.devkit`.

Single repository (`workspace.kind = plain`):

```text
<project>/
├── .devkit/                       nested Git repository
│   ├── .git/
│   ├── .gitignore
│   ├── config.json                schema 2, tracked
│   ├── config.local.json          ignored
│   ├── state.json                 ignored
│   ├── engine/                    portable only, ignored
│   ├── generated/                 ignored
│   ├── skills/
│   │   ├── <id>/                  ignored, reproducible
│   │   └── lock.json              tracked
│   ├── private/
│   │   ├── manifest.json          tracked
│   │   ├── <collected data>/      tracked
│   │   └── .staging/              ignored
│   ├── reports/                   tracked reports
│   ├── backups/                   ignored
│   └── profile/                   tracked
│       ├── AGENTS.md
│       ├── CONTEXT.md
│       ├── agents/                project-authored agents
│       ├── repos/                 per-repository profile links
│       └── skills/                project-authored skills
├── .opencode -> .devkit/generated/opencode
├── .openclaude -> .devkit/generated/openclaude
├── AGENTS.md -> .devkit/generated/AGENTS.md
├── WORKSPACE_CONTEXT.md -> .devkit/generated/WORKSPACE_CONTEXT.md
├── docs/private -> .devkit/private/docs        optional
└── product files
```

Multi-repository, superproject or mixed (`workspace.kind = multi-repo`,
`superproject` or `mixed`):

```text
<project>/
├── .devkit/                       the same single store
│   ├── config.json                workspace.kind + repositories[]
│   ├── private/
│   │   ├── manifest.json
│   │   ├── collected/<leaf>       default destination
│   │   └── <repo-id>/...          explicit -PrivateDestination
│   ├── skills/lock.json           one lock for the project
│   ├── reports/                   one report channel for the project
│   └── profile/repos/
│       ├── api/AGENTS.md
│       └── web/AGENTS.md
├── .opencode -> ...
├── api/                           own repository or submodule
│   ├── AGENTS.md -> .devkit/profile/repos/api/AGENTS.md
│   └── .git/info/exclude          local link excludes
└── web/                           own repository or submodule
```

Rules:

- The project root is the directory passed to `init`; every child repository
  listed in `config.json` `repositories[]` shares that root store.
- `repositories[]` entries are `{ id, path, kind, required, profile }`, with
  `kind = git | submodule | directory`.
- Collected data always lands under `<project>/.devkit/private`; the default is
  `collected/<leaf>`, and `-PrivateDestination <repo-id>/...` groups items by
  repository.
- The link is created back in the owning repository, and that repository's own
  `.git/info/exclude` receives the link path.
- Truly independent projects get separate `.devkit` stores; nothing is shared.
- `.devkit` is never tracked by a product repository and never nested inside a
  child repository while the root project already has one.

The product repository excludes `/.devkit`, `.opencode`, `.openclaude`, `AGENTS.md`,
`WORKSPACE_CONTEXT.md` through `.git/info/exclude`. The nested `.devkit` repository
tracks config, profile, private data, `skills/lock.json` and reports.

### 4.4 Core, runtime and project state compared

| Artifact | Core checkout | Installed runtime | Project state | Reason |
|---|---|---|---|---|
| `src/Core/**` | yes | no | no | build and catalog tooling; never runs as a project runtime |
| `src/Lib/**`, `src/Commands/**`, `DevKit.psd1`, `DevKit.psm1` | yes | yes | no | one shared runtime engine |
| `templates/**` | yes | yes | no | inputs for `init` and `setup` |
| `templates/skills/catalog.json` | yes | yes | no | pinned skill catalogue; not a skill folder |
| `devkit.ps1`, `devkit-git.ps1`, `devkit.cmd` | yes | yes | no | runtime entry points |
| `VERSION` | yes | yes | no | shipped version |
| `runtime.json` | no | generated | no | authoritative payload list and report default |
| `roms_package.json` | no | generated | no | RMS install contract |
| `.opencode/` authoring config | yes | no | no | maintainer agent only |
| `tests/`, `docs/`, `examples/`, `plan/`, `README.md`, `CHANGELOG.md`, `.git*` | yes | no | no | repository material, not runtime payload |
| `bootstrap/` | deleted | no | no | duplicate installer and old home |
| `.devkit/config.json`, `profile/`, `private/`, `skills/lock.json`, `reports/` | no | no | yes | project-owned state |
| `.devkit/skills/<id>/` | no | no | installed | reproducible from the catalog |
| `.devkit/engine/` | no | no | portable only | explicit copy for a portable project |
| `.devkit/generated/` | no | no | generated | disposable `setup` output |
| root `.opencode`, `.openclaude`, `AGENTS.md`, `WORKSPACE_CONTEXT.md` | no | no | links | generated project surface |
| product files | no | no | yes | never owned by DevKit |

The runtime package is the core checkout minus repository material and
`src/Core/`, plus generated `runtime.json` and `roms_package.json`. Project state
is data only; it contains no engine files except the explicit portable copy.
`templates/skills` ships the catalogue only and is never linked as a skill folder.

## 5. Roles, roots and target resolution

### 5.1 Role

`Get-DevKitRole` returns:

- `core` when the checkout contains `src/Core` and no `runtime.json`;
- `runtime` when it contains `runtime.json`.

Core refuses every runtime command:

```text
FAIL This is the devkit-core authoring checkout. Runtime commands must run through
     C:\roms\bin\devkit.cmd or a portable engine.
```

Tests do not run runtime commands from the checkout. They build the `.rms`,
extract it to a fixture root, set `DEVKIT_RUNTIME_ROOT`, and run that.

### 5.2 Runtime root

Resolution order:

1. the script root, when it contains `runtime.json` (portable or system);
2. `DEVKIT_RUNTIME_ROOT`, validated with `runtime.json` and `devkit.ps1`;
3. `C:\roms\devkit`.

`DEVKIT_RUNTIME_ROOT` is for tests and non-default install roots. It points at a
runtime, never at a core checkout. `DEVKIT_HOME` is removed.

### 5.3 Project root

- `init`: uses `-Path` (default current directory) as the new project root.
- runtime commands: `-Path` (default current directory), then walk up to the
  nearest `.devkit/config.json`.
- No config found: `FAIL Not a DevKit project. Run devkit init in the project root.`
- `init` inside an existing project: refuse nested state.
- A project root may contain submodules and independent child repositories listed
  in `config.json` `repositories[]`. They share the root `.devkit`; none gets a
  nested store.
- Portable runtime: the target must be its owner project. A portable engine at
  `A/.devkit/engine` refuses `-Path B`.
- System runtime: any project is allowed.

### 5.4 Entry wrapper

`devkit.cmd` runs `pwsh` when available, otherwise `powershell`, with
`-NoProfile -ExecutionPolicy Bypass -File "%~dp0devkit.ps1" %*`, and returns the
script exit code. `DevKit.psd1` and `DevKit.psm1` remain ordinary module files and
are imported by explicit path. Nothing is added to `PSModulePath`.

## 6. Package build contract

### 6.1 One enumerator

`src/Lib/Payload.ps1` owns:

- payload roots: `devkit.ps1`, `devkit.cmd`, `devkit-git.ps1`, `VERSION`, `src/Lib`,
  `src/Commands`, `src/DevKit.psd1`, `src/DevKit.psm1`, `templates`;
- `Get-DevKitPayloadFiles`: recursive walk with `-Force`, normalized to `/`,
  sorted, one entry per file;
- rejection of any path containing `test`, `.git`, `builder.ps1`, `builder.bat`;
- rejection of any file with the `Hidden` or `System` attribute;
- `Read-DevKitRuntimeManifest` and the copy/verify helpers used by portable init
  and update.

The same list drives the package build, the portable copy and `devkit update`.
There is no second payload list.

### 6.2 Build steps

`src/Core/Build-Package.ps1`:

1. Read `VERSION`.
2. Enumerate the payload.
3. Clean `build/stage`.
4. Copy the exact files to `build/stage`.
5. Write `runtime.json` with schema, name, version, the file list and the report
   default: `reportRemote` (issue URL) and `reportRepo` (`owner/name`) from the
   core checkout's `origin` when configured, otherwise both empty.
6. Write `roms_package.json` with `files` = the list + `runtime.json` +
   `roms_package.json`.
7. Run the ROMS builder against `build/stage`:
   `builder.ps1 <stage> -out build -v`.
8. Open the produced `.rms` and compare its entries with `runtime.json` and the
   manifest. Missing or extra entry fails the build.

`runtime.json` schema 1:

```json
{
  "schema": 1,
  "name": "devkit",
  "version": "<VERSION file content>",
  "reportRemote": "https://github.com/rrkroms/devkit-core/issues",
  "reportRepo": "rrkroms/devkit-core",
  "files": [
    "VERSION",
    "devkit.cmd",
    "devkit.ps1",
    "devkit-git.ps1",
    "src/DevKit.psd1",
    "src/DevKit.psm1",
    "src/Lib/...",
    "src/Commands/...",
    "templates/..."
  ]
}
```

`files` is the sorted payload list only; it does not include `runtime.json` or
`roms_package.json`. `reportRemote` and `reportRepo` come from the core checkout's
`origin`; both are empty when no remote is configured.

No wildcards, no directory entries, no reliance on builder recursion.

### 6.3 Manifest

```json
{
  "name": "devkit",
  "version": "<copied verbatim from VERSION>",
  "author": "Win2Droid",
  "architecture": "all",
  "commandName": "devkit",
  "executable": "devkit.cmd",
  "description": "Project-local development toolkit runtime.",
  "priority": 100,
  "dependencies": {
    "system": ["git", "powershell>=5.1"]
  },
  "files": [
    "..."
  ]
}
```

No `hooks`. No `environment_variables`. No `installDir`. `dependencies.system` is
documentation for the host requirement; ROMS ignores it, and DevKit enforces it
at startup with a clear error:

```text
FAIL Git is required. Install Git, reopen the terminal, and rerun devkit.
```

Install root is derived from `name`; the shim comes from `commandName` and
`executable`.

### 6.4 Dot-prefixed paths

The package contains exactly one dot-prefixed directory:
`templates/project/.devkit/profile/` with `AGENTS.md` and `CONTEXT.md`. They are
listed as individual files, are not Hidden, and do not contain `.git` or `test`.
The builder packs them unchanged. The enumerator rejects future `.git*`, `*test*`
and hidden payload files instead of relying on `-Force`.

## 7. Compatibility and update

### 7.1 Schemas

| Artifact | today | this change | Reader rule |
|---|---|---|---|
| `config.json` | none | 2 | 2 runs; >2 refuses. DevKit is not deployed in any project, so there is no existing data to migrate. |
| `private/manifest.json` | 1 | 2 | 1 keeps copy semantics; 2 uses link semantics; >2 refuses |
| `templates/skills/catalog.json` | - | 1 | 1 runs; >1 refuses |
| `.devkit/skills/lock.json` | - | 1 | 1 runs; drift reinstalls |
| `runtime.json` | - | 1 | 1 runs; mismatch warns/updates |

Semantic version decides update order and display only. Compatibility is decided
by schema. Version mismatch alone never blocks a command.

### 7.2 Matrix

| Situation | Behavior |
|---|---|
| Same schema, same version | run |
| Same schema, system newer than portable | run; print `devkit update` hint |
| Same schema, portable newer than system | run; `update` would downgrade and needs `-Force` |
| Portable schema older than system | run current command; print exact `devkit update` command |
| Config schema newer than runtime | refuse; print the exact `roms install devkit:=<version>` command |
| Private manifest newer than runtime | refuse; do not touch the store |
| Catalog or lock newer | refuse; print `devkit update` / catalog bump command |

Never auto-update. Never rewrite config implicitly.

### 7.3 Update

`devkit update` is portable-only.

1. Resolve the source runtime (`DEVKIT_RUNTIME_ROOT` or `C:\roms\devkit`).
2. Compare versions. Same: no-op. Older: refuse unless `-Force`.
3. Stage the source payload to `.devkit/engine.new`.
4. Verify `runtime.json` and `VERSION`.
5. Move `.devkit/engine` to `.devkit/engine.old`.
6. Move `.devkit/engine.new` to `.devkit/engine`.
7. Set `engine.version`; run the new engine's `setup -SkipValidate`.
8. On failure, restore `engine.old` and the previous config version.

Project state (`private/`, `skills/`, `reports/`, `profile/`, `config.json`) is
never overwritten.

### 7.4 Fresh config

DevKit is not deployed in any project yet. There is no earlier state to migrate and
no migration code.

- `init` writes a fresh schema 2 `config.json` with `engine.mode = system` by
  default and `engine.mode = portable` only when requested.
- A schema 1 config is refused with: `Unsupported config schema 1. DevKit has no
  earlier project data; run devkit init in a new directory.`
- A schema newer than 2 is refused with the exact `roms install devkit:=<version>`
  command.
- No config rewrite happens implicitly on `validate`, `doctor` or `private`.

### 7.5 Reports

Reports start as sanitized local files under `.devkit/reports/`. The default
remote target is the devkit-core repository issue URL, recorded in `runtime.json`
at build time from the core repository's `origin` remote. `runtime.json` records
both `reportRemote` (the issue URL) and `reportRepo` (`owner/name`) for `gh`.

If the core checkout has no `origin` remote at build time, both values are empty.
`init` then leaves the report target empty, and `report send remote` stays
prepare-only until the user sets `maintainer.reportRemote` (and the runtime has a
`reportRepo`). No repository URL is guessed or hardcoded.

- `init` writes that value to `maintainer.reportRemote` unless the user passes
  `-ReportRemote`.
- `report send -SendTarget remote -Approve` posts with
  `gh issue create --repo <owner>/<repo> --title <kind> --body-file <issue.md>`
  when the target is still the default, `gh` is installed and authenticated, and
  the report passes the existing sanitization check. It returns the issue URL.
- If the user or agent changed `maintainer.reportRemote` or `reportTarget`, DevKit
  only prepares `<report>.issue.md` and prints the URL. The user sends it
  manually.
- If `gh` is missing, unauthenticated or lacks access, the same prepare-only
  fallback applies with a clear message.
- Without `-Approve`, no network call is made.
- The report schema, tokens, counts and sanitization rules do not change.

This is the only report behavior change in this work. The local target flow is
unchanged.

## 8. Skills

### 8.1 Catalog

`templates/skills/catalog.json`, shipped:

```json
{
  "schema": 1,
  "skills": [
    {
      "id": "project-docs-manager",
      "source": "https://github.com/win2droid/agent-skills.git",
      "path": "project-docs-manager",
      "ref": "<40 lowercase hex>",
      "install": "mandatory"
    }
  ]
}
```

`install` is `mandatory` or `optional`. No vendored copy exists under
`templates/skills/`.

### 8.2 Install

1. Validate `ref` as 40 lowercase hex.
2. Clone `source` to a temporary directory.
3. Check out `ref`.
4. Copy `path` to `<project>/.devkit/skills/<id>`, excluding `.git`.
5. Compute a SHA-256 tree hash over sorted relative paths and file hashes.
6. Write `lock.json` entry: `id`, `source`, `path`, `ref`, `sha256`.
7. On ref change, preserve `extensions/installed.json` and `extensions/<id>/`.

`setup` installs all mandatory skills. Optional skills are installed only by
`devkit skills add <id>`.

### 8.3 Commands

| Command | Behavior |
|---|---|
| `devkit skills list` | catalog and installed state |
| `devkit skills add <id>` | install one optional skill |
| `devkit skills remove <id>` | remove optional; mandatory needs `-Force` |
| `devkit skills status` | compare lock hashes with installed content |
| `src/Core/SkillCatalog.ps1 check` | core-only; validate catalog refs |
| `src/Core/SkillCatalog.ps1 bump` | core-only; update a ref after review |

DevKit tests cover install, lock, drift, optional add/remove and extension
preservation against a local bare Git repository. Skill content tests stay in the
skill repository.

### 8.4 Generation

OpenCode and OpenClaude link the same project skills:

- `.devkit/profile/skills/` for project-authored skills, one directory link per
  skill;
- each installed `.devkit/skills/<id>/` from the catalogue.

The engine `templates/skills` directory is no longer linked into the generated
trees; after G7 it contains `catalog.json` only. OpenClaude receives the same
project-skill links as OpenCode (G8). The generated trees are rebuilt, never
edited.

## 9. Private data

### 9.1 Manifest schema 2

```json
{
  "schema": 2,
  "entries": [
    {
      "id": "0123456789ab",
      "source": "path/in/project",
      "destination": ".devkit/private/collected/name",
      "kind": "file",
      "linkType": "file",
      "status": "linked",
      "sha256": "...",
      "size": 123,
      "collectedAt": "2026-12-09T00:00:00Z",
      "prunedAt": "",
      "restoredAt": ""
    }
  ]
}
```

`kind` is `file` or `directory`. `linkType` is `file` or `entry-folder`. A file is
linked with a file symlink; a directory is linked with one entry-folder junction,
never one link per file inside it. A new file added to a linked entry folder is
visible through the junction automatically. Directories are one manifest entry
with a tree hash and total size. Legacy schema 1 entries are normalized to
`kind = file`, `linkType = file`, and keep the old copy/delete/restore behavior.

### 9.2 States

| State | Store | Source path | Meaning |
|---|---|---|---|
| `linked` | present | link to store | collected and usable |
| `pruned` | present | absent | working copy removed, private copy kept |
| `restored` | present | real copy | restored, private copy kept |
| `collected` | present | original copy | legacy schema 1 only |

### 9.3 Collect

1. Validate source: inside project, not `.git`, not `.devkit`, not a link, not
   tracked, not dirty, not sensitive by name.
2. Enforce size caps.
3. Stage the unit under `.devkit/private/.staging/<guid>`.
4. Verify source and stage hashes.
5. Move the unit to `.devkit/private/...`.
6. Create one entry-folder junction for a directory, or one file link for a file,
   with `Set-DevKitLink` (no `-AllowCopy`). Never link individual files inside a
   collected directory.
7. Add the original path to the product repository's local exclude.
8. Write the manifest entry.
9. Commit the store and manifest in the `.devkit` repository after `-Approve`.

If step 6 or 7 fails: remove the partial link, move the data back to the original
path, remove the manifest entry, rethrow. The source is never lost.

If the commit is not approved, the data stays linked and the command exits 3 with
the commit instruction. This matches the current approval model.

### 9.4 Prune and restore

- `prune`: verify the store hash and that the source is the expected link; remove
  the link; set `status = pruned`. The store remains; commit after `-Approve`.
- `restore`: verify the store hash; require the source to be absent; copy the
  store back; verify; set `status = restored`; commit after `-Approve`. The store
  copy remains as the private backup.
- `verify`: store hash; for `linked`, the link resolves to the store; for
  `restored`, the source copy matches.

### 9.5 Size caps

- 100 MiB per file (`100 * 1024 * 1024`).
- 500 MiB per collect operation.
- `-Force` bypasses both.
- Error names the measured size and points large data to a `datasets` mount:

```text
FAIL Private data is too large: 734 MB across 4 files (limit 500 MB).
     Move datasets to a datasets mount, or rerun with -Force.
```

The thresholds are parameters on `Invoke-DevKitPrivateCollect` with these
defaults, so tests can use small values without creating large files.

### 9.6 `.devkit` repository and remotes

`.devkit` is a standalone Git repository by design. It is not a submodule and is
excluded from the product repository.

- DevKit never adds, removes, rewrites or selects a remote for `.devkit`.
- If the user or agent configures a remote, the existing gateway may fetch or push
  to it with explicit approval; the remote is respected, not ignored.
- DevKit never pushes automatically after `private collect`, `prune` or `restore`.
  Commits stay local until an approved push is run.
- A raw-git path for the agent to operate on `.devkit` directly is a future
  optional feature (G11), not part of this change.
- `.devkit` must still be a real local directory; a reparse point is refused.
  `doctor` warns on a UNC project root.

## 10. Corrective register

| ID | Finding | Disposition | Phase |
|---|---|---|---|
| G1 | `private collect` copies; `prune` deletes the source without a link; `restore` copies back | Move + link + local exclude + rollback; manifest schema 2; legacy entries keep old semantics | 5a |
| G2 | No private-store size policy | 100 MiB/file, 500 MiB total, `-Force`, datasets hint | 5a |
| G3 | No `.devkit` remote/attach flow | `.devkit` stays standalone; user-managed remote is respected through the gateway; no auto-push; no remote configuration by DevKit | 8 (docs) |
| G4 | No runtime identity; core can run as runtime; no project walk-up | `core`/`runtime` roles; `src/Core`; owner check; walk up to `.devkit/config.json` | 5b |
| G5 | Payload lists duplicated in `Initialize-DevKitProject.ps1:29`, `bootstrap/Install-DevKit.ps1:40` and the build | One `Payload.ps1`; generated `runtime.json`; parity test | 5b, 5c |
| G6 | Version mismatch only warns | Schema matrix; fresh config schema 2; refuse incompatible; never auto-update | 5b |
| G7 | Skills vendored under `templates/skills` | Catalog + Git remote + full SHA + lock; install to `.devkit/skills`; preserve extensions | 5d |
| G8 | OpenClaude ignores project skills | Link `.devkit/profile/skills` and installed `.devkit/skills/<id>` into both trees; stop linking engine `templates/skills` | 6 |
| G9 | No engine update | `devkit update` for portable; staged swap; setup; downgrade `-Force` | 5e |
| G10 | Reports outside the 0.4 scope | Default target is the devkit-core repo issue URL; `report send remote` may post with `gh` only with `-Approve`; a user/agent override switches to prepare-only and manual send | 7a |
| G11 | Git gateway oversized | Keep the gateway as is; a future optional feature lets the agent use the `.devkit` repository Git directly | - |
| G12 | Docs and agent/model guidance overlap | One owner per fact: agent text and generated `AGENTS.core.md` in 7b; user docs in 8 | 7b, 8 |
| G13 | Inconsistent exit codes | Document the table; `validate` = 2; every command maps usage `1`, approval `3`, safety/policy `4` and missing Git `5`; tests pin each class | 5b, 8 |

G13 was added to the register after the original G1-G12 list. The mapping
covers `validate`, private data, skills, update, init/setup guards, reports and
the Git gateway.

### 10.1 Exit codes

| Code | Meaning |
|---|---|
| 0 | success |
| 1 | usage, config or environment error |
| 2 | validation failure |
| 3 | approval required |
| 4 | blocked by a safety or policy rule |
| 5 | missing runtime dependency (Git or PowerShell) |
| other | Git passthrough for `devkit git` |

Every command maps its failures. A missing approval exits `3`; a safety or
policy refusal exits `4`; usage, config and environment errors remain `1`. The
top-level script reads the code from the exception's `DevKitExitCode` data, so
a refusal keeps its code even when it is thrown deep inside a library function.
The report and Git gateway paths use the same table.

## 11. Removed and changed

| Path or behavior | Change | Why |
|---|---|---|
| `%USERPROFILE%\.devkit` | removed | hidden global state; RMS install replaces it |
| `DEVKIT_HOME` | removed | no global engine; `DEVKIT_RUNTIME_ROOT` only for location override |
| `DEVKIT_BACKUP_ROOT` | removed | backups belong to the project: `.devkit/backups` |
| `DEVKIT_CORE_REPOSITORY` | removed | ambient discovery hides configuration; use `init -CoreRepository` or `maintainer.coreRepository` |
| `bootstrap/Install-DevKit.ps1` | deleted | duplicates payload and installs to the old home |
| `.devkit-core-source` marker | removed | replaced by explicit config |
| `engine.mode = global` | removed | fresh config uses `system`; no old project data exists |
| `engine.mode = vendored` | removed | fresh config uses `system`; `portable` is opt-in |
| `Copy-DevKitEnginePayload` | deleted | hardcoded payload list |
| `Test-DevKitProject.ps1` | renamed `Invoke-DevKitValidation.ps1` | the builder drops any path containing `test` |
| `templates/skills/<id>/` | deleted | vendored copies go stale; install from Git at a pinned SHA |
| `templates/skills/.gitkeep` | deleted | `.git*` is dropped by the builder; replaced by `catalog.json` |
| `Get-DevKitHome` | deleted | no home directory |
| `docs/`, `tests/`, `plan/`, `examples/`, `src/Core/` | not packaged | core-only material |
| `README.md`, `CHANGELOG.md`, `.git*` | not packaged | repository material |
| `init` default engine | `system` | matches the installed package |
| `init -EngineMode` | `system` or `portable` | explicit choice |
| `config.json` | schema 2 | explicit engine model only; no skills section |
| `private/manifest.json` | schema 2 | linked entries |
| `templates/skills/catalog.json` | new | pinned skill source of truth |
| `runtime.json` | new | single runtime file list and report default |
| `roms_package.json` | new | RMS install contract |
| `devkit.cmd` | new | RMS executable wrapper |
| `devkit update` | new | portable engine update |
| `devkit skills` | new | mandatory/optional skill management |
| `templates/skills` in generated trees | no longer linked | it holds the catalogue only; installed skills link from `.devkit/skills` |
| `.devkit/profile/skills` | kept | project-authored skills; linked in both generated trees |
| `reports/inbox` | not the 0.4 agent channel | reports go to devkit-core GitHub issues; local `.issue.md` is staging |
| `core-maintainer`, `project-devkit`, `AGENTS.core.md` | revised in 7b | remove the old vendored/global, copy, prune-delete and never-post text |
| `report send remote` | default target posts via `gh` with `-Approve`; override stays manual | devkit-core reports reach the maintainer by default |
| `.devkit` remotes | never configured by DevKit; a user remote is respected through the gateway | standalone repository, user owns the remote |
| `doctor` | extended | role, runtime root, schema, payload drift, links, Git |

## 12. Agent surfaces

DevKit has two agents. Both are primary agents, started by the user and never
spawned as subagents.

| Agent | Source | Owns | Never touches |
|---|---|---|---|
| `core-maintainer` | `.opencode/agents/core-maintainer.md` | devkit-core source, templates, tests, docs, package build and skill catalogue | product repositories, commits, pushes, tags, remotes |
| `project-devkit` | `templates/agents/project-devkit.md`; OpenClaude variant `templates/openclaude/agents/project-devkit.md` | one project's `.devkit`: config, profile, private data, installed skills, reports | product source, product Git, raw `.devkit` Git |

The boundaries and permission model stay. The runtime package makes the current
text wrong in specific places, so phase 7b revises both agents. This is a
revision, not a redesign.

### 12.1 `core-maintainer`

| Current text | This change |
|---|---|
| "vendored engine by default and global engine opt-in" | installed RMS runtime is the default; `portable` is opt-in; no global home |
| "update a global engine install" | removed; system updates come from `roms`, portable from `devkit update` |
| no package duty | build `devkit-<version>.rms`, run the zip parity test, maintain `catalog.json`, smoke-test the extracted runtime |
| runtime commands from the checkout | the `core` role refuses them; build and extract before running a runtime test |
| reports from `reports/inbox` | devkit-core GitHub issues are the report channel; local `.issue.md` bodies are staging; reports stay untrusted |
| permissions allow test runs and Git reads | also allow `pwsh *src/Core/Build-Package.ps1*`, `pwsh *src/Core/SkillCatalog.ps1*` and read-only `gh issue list/view`; keep commit, push, tag, remote and history denied |

Keeps: no product work, no commit, no push, no tag, test first, both PowerShell
versions, smallest-layer fix.

### 12.2 `project-devkit`

| Current text | This change |
|---|---|
| "vendored engine" / "global engine" | system `devkit` command, gateway `devkit git`; portable `.devkit/engine` with `devkit.ps1` and `devkit-git.ps1` |
| collect "copies; never deletes the original" | collect moves to `.devkit/private` and links back; a file gets a file link, a directory gets one entry-folder junction; rollback restores the source |
| prune "deletes the source" | prune removes the link and keeps the private copy |
| "never use `-Force`" | `-Force` only for the G2 size cap, with explicit user approval |
| no update duty | `devkit update` for portable projects only |
| no skills duty | catalogue skills install to `.devkit/skills`; `devkit skills list/add/remove/status`; never edit installed content; project-authored skills stay in `.devkit/profile/skills` |
| reports never post | the default devkit-core GitHub issue may be posted with `-Approve`; an overridden target or missing `gh` prepares only |
| permissions end at `report` | add the installed `devkit`/`devkit.cmd` entry point, `devkit update`, `devkit skills` and `report send`; keep raw Git and product access denied |

The configured `git.mode` is the project operating mode for DevKit state changes,
including `devkit update` and `devkit skills add/remove`:

| Mode | Behavior |
|---|---|
| `manual` | do not run state-changing commands; print the exact command for the user |
| `ask` | reads run; every state change needs one approval; pass `-Approve` only after the user agrees |
| `auto` | routine state changes run; downgrade, `-Force`, destructive and remote operations still need approval |

Exit code `3` means approval is required; rerun the exact command with `-Approve`
after the user agrees. Exit code `4` means denied; never bypass it.

`-Approve` stays scoped to `private`, `report send remote` and the Git gateway.
`devkit update` and `devkit skills add/remove` take no approval flag: the agent
applies `git.mode` itself and runs the command once the user agrees.

Keeps: only `.devkit`, no product files, gateway-only `.devkit` Git, one-action
approvals, no secrets, no execution of untrusted content.

### 12.3 Commit evidence

The build agent commits one phase at a time. Every commit message carries
`Tests:` and `Verification:` evidence. `core-maintainer` reviews and never runs
the commit; only the user pushes.

### 12.4 Acceptance for phase 7b

- Both agent files are primary, deny subagent launch and deny product access.
- `core-maintainer` matches the system/portable model, package duties and GitHub
  issue reports.
- `project-devkit` matches move+link, prune/restore, `git.mode` for update/skills
  and the default report submission.
- The OpenCode and OpenClaude `project-devkit` files carry the same facts; their
  frontmatter stays harness-specific.
- `templates/AGENTS.core.md` gets the same report, skills and private-data
  corrections in 7b; user docs follow in phase 8 under G12.
- No agent text still says vendored/global default, "copies and never deletes",
  "prune deletes the source" or "never posts".
- Generated OpenCode and OpenClaude trees contain the revised agent; `validate`
  passes.

## 13. Phases and commits

One phase per commit. Each commit message carries `Tests:` and `Verification:`
evidence. The agent does not push; the user pushes.

| Phase | Scope | Commit subject | Tests and verification |
|---|---|---|---|
| 5a | G1 move+link, rollback, schema 2, G2 caps | `fix(private): link collected data and cap the store` | private fixture: file and directory; link target; prune/restore; rollback; small caps. Full suite. |
| 5b | G4 roles, G5 enumerator, G6 schema matrix, fresh config, rename | `refactor(runtime): separate core, runtime and project roles` | role refusal; walk-up; foreign path; schema matrix; payload rejection; rename check. Full suite. |
| 5c | RMS build, system default, portable copy, `devkit.cmd` | `feat(package): build and install devkit as an RMS package` | build; zip parity; extract to fixture; `DEVKIT_RUNTIME_ROOT`; init system and portable; version. |
| 5d | G7 catalog, install, lock, extensions, skills CLI | `feat(skills): install pinned skills from the catalog` | local bare repo; mandatory install; lock hash; drift; optional add/remove; extension preservation. |
| 5e | G9 update, staged swap, downgrade guard | `feat(update): update portable engines from the system runtime` | same version no-op; newer copy; newer setup; downgrade refused; `-Force`; rollback. |
| 6 | G8 OpenClaude project skills | `fix(generator): link project skills into OpenClaude` | both trees contain profile and installed skill links; engine catalogue is not linked; validate passes. |
| 7a | G10 report default remote, `gh` submit, override fallback | `feat(reports): submit reports to devkit-core by default` | default posts with fixture `gh`; override prepares only; no approval means no network; sanitization unchanged. |
| 7b | Agent surfaces `core-maintainer`, `project-devkit`, generated `AGENTS.core.md`; commit evidence | `feat(agents): update DevKit agents for the runtime package` | primary/no-subagent; required facts in both harness copies; generated output; permissions include update/skills/`gh` read; validate. |
| 8 | G12 docs, G13 table, removals, CHANGELOG | `docs: document the runtime package and project isolation` | full suite; package build; extracted runtime smoke test; docs consistency. |

## 14. Test strategy

- Unit and fixture tests use temporary directories and local bare Git
  repositories. No network and no skill-content assertions.
- Runtime tests never execute from the core checkout. They build the `.rms`,
  extract it, set `DEVKIT_RUNTIME_ROOT`, and invoke the extracted `devkit.cmd`.
- The package parity test is mandatory: zip entries must equal `runtime.json` plus
  `roms_package.json`. A missing or extra entry fails.
- The mode matrix must stay green: `system` and `portable` for a new project,
  a project with private data, a project with skills, and an existing project.
- G1 tests cover the rollback path by forcing link creation to fail.
- G2 tests pass small thresholds; no large files.
- G9 tests use two fixture runtime roots; no `roms` install and no admin.
- Agent template tests assert primary mode, no subagent launch, no product access,
  and the required facts in both OpenCode and OpenClaude `project-devkit`; they
  do not require byte equality.

## 15. No migration

DevKit is not deployed in any project. There is no earlier project state, no global
home and no vendored skill copy to migrate.

- New projects start from a fresh schema 2 `config.json`.
- A schema 1 config is refused; the user re-initializes in a new directory.
- The legacy `%USERPROFILE%\.devkit` directory is not read or moved.
- The legacy `templates/skills` content is deleted, not migrated.
- Private manifest schema 1 remains readable for the same future reason, but no
  existing store is expected.

## 16. Decisions

Decided:

- package name `devkit`; command `devkit`; executable `devkit.cmd`; priority 100;
- install root `C:\roms\devkit`; shim `C:\roms\bin\devkit.cmd`;
- no hooks, no environment variables, no post-install scripts;
- system mode default; portable only by explicit command;
- fresh config schema 2; no migration code;
- explicit generated file list; no wildcards;
- schema decides compatibility, not version;
- skills from Git at full SHAs; no vendored copies;
- private data moves and links; file link for a file, one entry-folder junction
  for a directory; caps with `-Force`;
- `dependencies.system` stays in the manifest and DevKit keeps the in-app error;
- `.devkit` is a standalone repository; user-managed remotes are respected through
  the gateway; DevKit never configures or auto-pushes;
- reports default to the devkit-core issue target and may post with `gh` only with
  `-Approve`; an override switches to prepare-only and manual send;
- git gateway stays as is; direct `.devkit` git for agents is a future optional
  feature;
- exit codes follow the table for every command: usage `1`, validation `2`,
  approval `3`, safety/policy `4`, missing Git `5`;
- one phase per commit; the build agent commits, only the user pushes;
- both DevKit agents stay primary with the current boundaries; phase 7b revises
  them for the runtime package;
- `project-devkit` follows `git.mode` for `update` and `skills`, not a new
  per-command rule;
- reports go to devkit-core GitHub issues by default; an override is prepare-only;
- `core-maintainer` reads reports as GitHub issues and never posts.

No open items.

## 17. Definition of done

- [ ] `build/devkit-<version>.rms` builds from the core checkout; `<version>` is
      the `VERSION` file content, not a value chosen by an agent.
- [ ] Zip entries equal `runtime.json` plus `roms_package.json`.
- [ ] Extracted runtime runs `devkit version`, `init`, `setup`, `validate`,
      `private`, `skills`, `update`, `report`, `git`.
- [ ] `roms install .\devkit-<version>.rms` installs to `C:\roms\devkit` and creates
      `C:\roms\bin\devkit.cmd` (user-run check).
- [ ] A system project and a portable project both pass the mode matrix.
- [ ] `devkit update` moves a portable project forward and rolls back on failure.
- [ ] `private collect` links a file with a file link and a directory with one
      entry-folder junction; a new file in the linked directory is visible.
- [ ] `report send remote` posts to the devkit-core target with `-Approve` and
      falls back to a prepared issue body when overridden or `gh` is unavailable.
- [ ] No `%USERPROFILE%\.devkit`, `DEVKIT_HOME` or `DEVKIT_CORE_REPOSITORY`
      reference remains in runtime code or docs.
- [ ] No vendored skill content remains under `templates/skills`.
- [ ] No schema 1 migration code exists; a schema 1 config is refused clearly.
- [ ] Runtime payload matches §4.4: no `src/Core`, tests, docs, plan, examples,
      authoring config or repository material is packaged.
- [ ] Both DevKit agents are primary, revised and generated in both harness trees;
      no stale vendored/global, copy, prune-delete or never-post text remains.
- [ ] Full `tests\Test-DevKitCore.ps1` passes.
- [ ] `VERSION` is left unchanged unless the owner bumps it; `CHANGELOG.md`
      records the model change under the owner's heading.
