# Commands

Use the installed `devkit` command for a system project. A portable project can
use `devkit` or its own `<project>\.devkit\engine\devkit.ps1`; the portable
engine only serves its owner project or a subdirectory of it. A core checkout
refuses runtime commands.

```powershell
devkit <command> -Path <project> [options]
```

## `init`

Creates `.devkit/config.json`, the project profile, the project context and the
project DevKit Git repository. It does not generate the agent layer.

```powershell
devkit init -Path C:\dev\my-project
```

| Option | Default | Meaning |
|---|---|---|
| `-ProjectId` | folder name, normalized | Lowercase kebab-case project id |
| `-ProjectName` | folder name | Display name |
| `-WorkspaceKind` | `plain` | `plain`, `multi-repo`, `superproject` or `mixed` |
| `-EngineMode` | `system` | `system` or `portable` |
| `-PrivateData` | `none` | Comma-separated `docs`, `datasets`, `secrets` or `none` |
| `-NoOpenCode` | off | Do not enable OpenCode in the config |
| `-OpenClaude` | off | Enable OpenClaude in the config |
| `-CoreRepository` | empty | Record the `devkit-core` checkout used for local report sends |
| `-ReportRemote` | runtime default | Override the packaged `devkit-core` issue URL |
| `-Force` | off | Replace an existing config and portable engine |

`init` refuses to overwrite an existing config or portable engine without
`-Force`. It creates the project directory when it does not exist. Git is
required because `.devkit` is a Git repository.

`init` also:

- Writes a schema 2 config with `engine.mode` set to `system` or `portable`.
- Records the running runtime version as `engine.version`.
- Copies the runtime payload and `runtime.json` into `.devkit/engine` only in
  portable mode.
- Copies the packaged `reportRemote` into `maintainer.reportRemote` unless
  `-ReportRemote` is passed.
- Records `maintainer.reportTarget` only when `-CoreRepository` is passed and
  points at a Git checkout.
- Creates `.devkit` as a Git repository with `.gitignore`.
- Never sets or reads `user.name`, `user.email` or any signing or GPG config in
  any repository. Git uses your normal Git configuration; when no identity is
  configured, Git fails the commit with its own error.
- Creates the initial commit when `git.initialCommit` is `true` (default).
- Adds `/.devkit` to the parent repository's `.git/info/exclude` when the parent
  is a Git repository.

## `setup`

Reads the config and profile, installs mandatory skills, generates the agent
layer, creates the links and repairs the project DevKit repository.

```powershell
devkit setup -Path C:\dev\my-project
```

| Option | Default | Meaning |
|---|---|---|
| `-Config` | `.devkit/config.json` | Alternate config path |
| `-Force` | off | Replace existing non-link paths after backup |
| `-DryRun` | off | Print the plan without changing files |
| `-SkipValidate` | off | Do not validate after setup |
| `-NoToolMigration` | off | Skip real tool-folder migration without refusing; leaves real folders untouched |

`setup` is idempotent. Existing links that already point to the generated
target are left unchanged. An existing regular file or directory is replaced
only with `-Force`, and the old path is copied to
`.devkit/backups/<timestamp>-<id>` first. Links are recorded as a path and
target in `links.txt` in the backup directory.

`setup` installs or refreshes the mandatory skills from the engine catalog.
Each skill is cloned from its pinned Git source, so the first run needs network
access. `setup` also creates the DevKit repository when it is missing, restores
the required `.gitignore` entries, and creates the initial commit when
`git.initialCommit` is `true` and the repository has no commit yet.

Generated output:

```text
.devkit/generated/
├── AGENTS.md
├── WORKSPACE_CONTEXT.md        (when the context file exists)
├── secrets.example.env         (when secrets are configured)
├── agents/
│   └── project-devkit/
│       ├── AGENT.md
│       ├── AGENT.openclaude.md
│       ├── git.md
│       ├── private-data.md
│       ├── inventory.md
│       ├── sync.md
│       ├── reports.md
│       └── setup.md
├── skills/
│   └── <skill-id>/
├── tools.json
└── tools/
    ├── opencode/
    │   ├── opencode.json
    │   ├── agents/
    │   └── skills -> ../../skills
    └── openclaude/
        ├── agents/
        ├── skills -> ../../skills
        └── settings.routing.example.json
```

The packaged `templates/tools.json` registry controls tool structure and default
enablement. An explicit `tools.<id>` config value wins over `defaultEnabled`; an
enabled unknown ID is an error. `.devkit/generated/tools.json` records only the
enabled tools and their resolved project-relative paths. It is regenerated from
the packaged registry and config on every setup, so editing it cannot change the
next result.

The OpenCode config selects `project-devkit` as `default_agent`. The OpenCode
directory contains the engine OpenCode definitions, neutral project agents from
`.devkit/profile/agents/` and OpenCode overlay agents. The OpenClaude directory
uses the engine `AGENT.openclaude.md` definitions plus OpenClaude overlay agents;
overlay agents never cross tools. The canonical `.devkit/generated/skills/`
tree links installed `.devkit/skills/<id>/` trees, neutral skills from
`.devkit/profile/skills/` and skills from enabled tool overlays. Each tool's
`skills` entry links that shared tree, or falls back to a complete copy that
`validate` compares by relative path and file hash.

`agents/` holds the generated definition variants and on-demand task
procedures. The always-loaded agent definition routes to each context file; it
does not contain the full procedure. `setup` clears and rewrites the tree and
removes the legacy `agent-context/` tree, and `validate` rejects a missing or
stale file.

Workspace links:

```text
AGENTS.md              -> .devkit/generated/AGENTS.md
WORKSPACE_CONTEXT.md   -> .devkit/generated/WORKSPACE_CONTEXT.md
.opencode              -> .devkit/generated/tools/opencode
.openclaude            -> .devkit/generated/tools/openclaude
```

A root tool link that already resolves inside `.devkit/generated/` is managed
and retargets without `-Force`. Other existing links require `-Force`. Cleanup
never deletes a real user-owned tool directory. Disabled managed links and stale
generated tool folders are removed after enabled replacements have been
generated.

Each configured repository gets `AGENTS.md` -> its profile.

Each configured `link` folder gets a live link at its target. A folder link is
not a copy: files and subfolders created inside the target are immediately
visible in the source. A `manage` folder is checked in place and is not linked.
When `exclude` is true, the target is added to the nearest Git repository's
local `.git/info/exclude`.

### Existing tool-folder migration

A real `.opencode` or `.openclaude` directory for an enabled tool is not replaced
silently. `setup -DryRun` reports the planned migration and changes nothing.
Without `-Force`, setup stops before installing skills or generating files and
prints the command to approve the migration:

```powershell
devkit setup -Path C:\dev\my-project -Force
```

Before migration, the real folder must not be tracked by its parent project or
by the project DevKit repository. If it is tracked, untrack it with the reported
`git rm --cached` step first. An existing
`.devkit/profile/tools/<tool-id>/` destination is never merged or overwritten;
move it aside or resolve it before rerunning.

`-NoToolMigration` skips real tool-folder migration without refusing and leaves
real folders untouched. It prints `Skipped real tool-folder migration: <root>`
and skips automatic validation while real tool roots remain; `-SkipValidate`
still applies. `-DryRun` prints `Migration skipped`. Ordinary setup still
refuses without `-Force`, and reset still refuses real tool folders.

Migration is staged:

1. Copy the complete original folder into `.devkit/backups/`.
2. Build a staging overlay. Skip links into `.devkit/generated/`,
   `.devkit/skills/` or `.devkit/profile/`, and skip byte-identical generated
   agents and skills. Config files are copied by effective content even when
   linked into those trees. Preserve all other user entries.
3. Promote the new overlay and generate the replacement while the real root is
   still usable. Validate the content, create and verify a temporary root link,
   then move the original into the backup and activate the link.
4. Validate the swapped root. On failure, remove the temporary link and new
   overlay and restore the original real folder. Backups are retained.

The persistent overlay is local-only. Setup adds `/profile/tools/` to the
project DevKit `.gitignore` and never stages it. Later setup runs use the overlay
as input without another migration or backup.

Overlay behavior:

- `agents/*.md` is scoped to the owning tool. An identical duplicate collapses;
  a different definition with the same ID stops setup. Nested directories are
  preserved but not linked or reported as agents by the tools.
- `skills/<id>/` joins the shared canonical skills tree for every enabled tool.
  Installed skills are the base, neutral profile skills retain their override
  order, and enabled overlays follow. Different content for one ID is a
  conflict; identical duplicates collapse. Disabled overlays contribute
  nothing.
- An overlay `opencode.json` is the OpenCode config base. Unrelated settings and
  permissions are preserved, managed rules are reapplied, and `default_agent`
  stays `project-devkit`. Copy-adapter configs are copied verbatim.
- Remaining entries, including `command/` and `plugins/`, are linked into the
  generated tool folder with the normal verified-copy fallback. A collision
  with a DevKit-managed entry stops setup.

### Tracked tool templates

A project can track shared per-tool defaults in
`.devkit/profile/tool-templates/<tool-id>/`. DevKit never creates, modifies,
deletes or commits template files, and `init` creates no template directory;
the team authors the tree and commits it to the project DevKit repository like
any other profile file. `.devkit/profile/tools/<tool-id>/` stays the ignored
local overlay.

Every setup, including `-DryRun`, validates all template trees before changing
any file and refuses with exit `4` when a tree contains:

- an entry directly under `profile/tool-templates/` that is not a registered
  tool id (including disabled tools that are not in the registry),
- a link target that is absolute, contains `..`, escapes the project or
  resolves into a reserved managed path (`.devkit/generated`,
  `.devkit/engine`, `.devkit/backups`, `.devkit/mounts`, `.devkit/sync`,
  `.devkit/reports`, `.devkit/state.json` or `.devkit/config.local.json`),
- a secret-like file or directory name,
- private-key blocks, known provider token formats, Bearer or JWT tokens, or a
  sensitive key/value assignment with a non-placeholder value (`$NAME`,
  `${NAME}`, `{{...}}`, `<...>`, `your-*`, `example*`, `changeme`, `redacted`
  and `xxxx*` placeholders are accepted),
- an absolute Windows, UNC or POSIX path, a `~` home path or a `..` traversal
  segment in text or JSON string values, or
- a `skills` directory; shared skills belong in `.devkit/profile/skills/`.

`validate` checks the same trees and fails with exit `2`.

Setup resolves each tool layer by layer. The OpenCode config starts from the
engine template, then the tracked template `opencode.json`, then the local
overlay `opencode.json`: non-permission properties override earlier layers, the
`permissions` array comes from the most specific layer that supplies one (local,
then template, then engine), missing engine and private-data rules are appended,
exact duplicates collapse and `default_agent` stays `project-devkit`. Arrays are
never unioned across layers. Copy-adapter configs are copied verbatim: local
overlay first, then tracked template, then engine template.

Template agents are additive after the canonical generated agents and neutral
OpenCode-only profile agents. New IDs are added; byte-identical duplicates
collapse to the earlier source; different content for an existing ID stops
setup with exit `4`. Local overlay agents follow the same rule against tracked
templates, so an overlay cannot silently replace a template definition.
Arbitrary top-level template entries are consumed before local entries; a local
entry with the same name and identical kind and content collapses to the
template source, and a same-name entry with different kind or content stops
setup with exit `4`. A disabled tool consumes nothing, but its template tree is
still validated.

## `validate`

Checks the config, runtime payload, generated files, links, Git excludes,
folders, private data, skills, the project DevKit repository and the state hash.

```powershell
devkit validate -Path C:\dev\my-project
```

Validation fails when:

- The config is invalid, has schema 1, or has a schema newer than 2.
- The configured engine is missing, is not a runtime, or has an incomplete
  payload.
- The workspace root is missing.
- A generated file is missing or a root link points to the wrong target.
- A generated agent context file is missing, stale or has the wrong engine
  version.
- The generated tool registry is missing or stale, a legacy or disabled tool
  folder remains, or a tool agents tree contains nested content.
- A shared skills fallback copy differs from the canonical tree, or enabled
  overlays contain conflicting agent or skill IDs.
- An overlay agent, config or arbitrary entry is missing or stale, or the
  local-only `profile/tools/` tree is tracked.
- A tracked tool template under `.devkit/profile/tool-templates/` contains a
  refused path, link target, secret-like name or content, an unknown tool ID or
  a `skills` directory.
- A generated OpenCode config is missing the default agent, the `.env` deny or
  the private-data permission rules.
- A mandatory skill is missing, has drift, or is not in the expected state.
- The project DevKit repository is missing, invalid or tracks an ignored path.
- A managed path is tracked by Git or is not excluded locally.
- A required `.devkit/.gitignore` entry is missing.
- A configured `link` folder source or `manage` target is missing when it is
  required, or a link points to the wrong target.
- A configured private path is missing when it is required, or its local exclude
  is missing.
- The private-data manifest is invalid.
- The config, profile, context or engine changed since the last `setup`.

A DevKit repository with uncommitted changes is a warning, not a validation
failure. An engine version mismatch is also a warning; compatibility is decided
by schema. The exit code is `0` on success and `2` on failure.

## `doctor`

Checks the host and, when initialized, the project:

```powershell
devkit doctor -Path C:\dev\my-project
```

It reports the PowerShell version, Git, the engine role, the runtime root and
payload, file-link and directory-link support, config validity, engine mode,
engine root and version, schema hints, workspace root, DevKit repository state
and whether the recorded maintainer path and local report target exist. It also
warns when a `CONTEXT.md` sits directly under `.devkit/private/` that
`instructions.context` does not reference.

A missing maintainer path, uncommitted DevKit changes, missing file symlinks
and an unreferenced private context file are warnings. Missing directory links,
an incomplete runtime payload, an invalid config, an invalid project DevKit
repository and a missing workspace root are failures. The exit code is `0` when
there are no failures and `1` when there is at least one failure.

## `git`

Runs a Git command against the project DevKit repository at `.devkit`. The
gateway never operates on a product repository and never leaves `.devkit`.

```powershell
devkit git -Path C:\dev\my-project -GitArgumentsJson '["status"]'
devkit git -Path C:\dev\my-project -GitArgumentsJson '["add", "private/report.pdf"]'
devkit git -Path C:\dev\my-project -GitArgumentsJson '["commit", "-m", "Add report"]' -Approve
```

| Option | Default | Meaning |
|---|---|---|
| `-GitArgumentsJson` | `["status"]` | JSON array of Git arguments |
| `-Approve` | off | Approve one scoped write for this invocation |

For direct Git-style arguments, use the system gateway shown above or the
portable engine's `devkit-git.ps1`:

```powershell
C:\dev\my-project\.devkit\engine\devkit-git.ps1 --devkit-project C:\dev\my-project status
C:\dev\my-project\.devkit\engine\devkit-git.ps1 --devkit-project C:\dev\my-project --devkit-approve commit -m "Add report"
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
- Writes a sanitized capability report on a denial when `git.onLimit` is
  `report`.

Exit code `3` means approval is required. Exit code `4` means the gateway
denied the command. Rerun with `-Approve` or `--devkit-approve` only after the
user agrees to the exact action.

## `private`

Moves accepted project data into `.devkit/private`, links the original path back,
records a SHA-256 hash and commits through the gateway. The manifest is
`.devkit/private/manifest.json`.

```powershell
devkit private -Path C:\dev\my-project -PrivateAction collect `
  -PrivateSource notes/research.md -Approve
devkit private -Path C:\dev\my-project -PrivateAction verify
devkit private -Path C:\dev\my-project -PrivateAction prune `
  -PrivateId <id> -Approve
devkit private -Path C:\dev\my-project -PrivateAction restore `
  -PrivateId <id> -Approve
devkit private -Path C:\dev\my-project -PrivateAction list
```

| Option | Default | Meaning |
|---|---|---|
| `-PrivateAction` | `list` | `collect`, `verify`, `prune`, `restore` or `list` |
| `-PrivateSource` | empty | File or directory inside the project |
| `-PrivateDestination` | `collected/<name>` | Relative destination under `.devkit/private` |
| `-PrivateId` | empty | Manifest entry id for `verify`, `prune` or `restore` |
| `-PrivateAll` | off | Select every collected entry for `prune` |
| `-Approve` | off | Commit the collected data, prune or restore |
| `-Force` | off | Bypass the private-store size caps |

`collect` refuses tracked files, dirty files, path escapes outside the project
or `.devkit/private`, links, `.git` metadata, `.devkit` content and known secret
file names such as `.env`, private keys and credential stores. It copies into a
staging directory, compares SHA-256 hashes, moves the verified copy into place,
removes the source and links the original path back. A file gets a file link; a
directory gets one entry-folder junction. If link creation or the local exclude
fails, DevKit removes the partial link and restores the source. It writes the
manifest and commits through the gateway after `-Approve`.

The default caps are 100 MiB per file and 500 MiB per collect operation.
`-Force` bypasses both; use it only with explicit user approval, and prefer a
`datasets` mount for large data.

`prune` requires `-Approve`. It re-hashes the committed copy, verifies that Git
tracks it and it is clean, re-hashes the source, then removes the source link.
The committed private copy remains. It refuses to remove a changed, tracked or
dirty source.

`restore` requires `-Approve`. It copies a pruned entry back, verifies the hash
and refuses to overwrite an existing source. The private store copy remains.

`verify` checks every manifest entry or one `-PrivateId`. `list` prints the id,
status, size and source for each entry.

## `inventory`

Builds and checks the unified private-data inventory at
`.devkit/private/manifest.json` (schema 3). It includes ordinary private tracked
inputs and metadata for generated, runtime, local-overlay, backup, mount, audit
and other local-only files. The manifest and collected content remain in the
independent private DevKit repository.

```powershell
devkit inventory -Path C:\dev\my-project -InventoryAction scan
devkit inventory -Path C:\dev\my-project -InventoryAction list
devkit inventory -Path C:\dev\my-project -InventoryAction status
devkit inventory -Path C:\dev\my-project -InventoryAction verify
devkit inventory -Path C:\dev\my-project -InventoryAction register `
  -InventoryPath notes/custom.md -InventoryTracking product-excluded
```

| Option | Default | Meaning |
|---|---|---|
| `-InventoryAction` | `status` | `scan`, `list`, `status`, `verify` or `register` |
| `-InventoryPath` | none | Project-relative file or directory for `register` |
| `-InventoryTracking` | `devkit-ignored` | `devkit-tracked`, `devkit-ignored`, `product-excluded`, `external-link`, `devkit-git` or `local-only` |

`scan` updates the manifest but does not commit it. `list` prints recorded
entries. `status` reports live-versus-recorded differences without changing
files. `verify` validates collected lifecycle entries, hashes, links and
tracking classes and exits `2` on failure. `init` creates the manifest, `setup`
refreshes it, and `private collect` updates both the lifecycle entries and the
unified inventory.

`register` explicitly classifies a file without collecting or committing it.
`devkit-tracked` (`devkit-git`) records a private source for a later commit;
`devkit-ignored` (`local-only`) adds a DevKit ignore rule; `product-excluded`
adds a local product exclude; `external-link` records only the link. Secret
containers, product-tracked candidates and unsafe paths are refused.

Inventory classes include `devkit-tracked`, `devkit-ignored`,
`product-excluded`, `product-tracked-violation`, `external-link` and
`unclassified`. External datasets contribute mount entries only; external links
are never followed to enumerate or hash their contents. Secret values are never
recorded.

Development-document rules and the content-review recommendation contract are
in `docs/INVENTORY.md`. Registration and commits remain separate approved
operations.

## `sync`

Inspects workspace state, adopts current state into a private checkpoint,
performs an explicitly scoped reset or uncommit, creates approved selective
coordinated commits, creates and switches approved local branches, applies
approved coordinated merges and cherry-picks, or runs an approved coordinated
fetch, pull or push against explicitly named remotes. An approved `rebase`
replays affected branches onto a new base and is the only history-rewriting
action; it requires an explicit owner confirmation and never publishes. The
engine never aligns submodule pins implicitly, and fetch never merges.

```powershell
devkit sync -Path C:\dev\my-project -SyncAction status
devkit sync -Path C:\dev\my-project -SyncAction adopt -Approve
devkit sync -Path C:\dev\my-project -SyncAction reset -Scope product -To <commit> -Approve -PreserveLocal
devkit sync -Path C:\dev\my-project -SyncAction uncommit -Scope devkit -To <commit> -Approve -PreserveLocal
devkit sync -Path C:\dev\my-project -SyncAction reset -Scope workspace -To <checkpoint> -Approve -PreserveLocal
devkit sync -Path C:\dev\my-project -SyncAction commit -Message 'Update project files' -Approve
devkit sync -Path C:\dev\my-project -SyncAction branch -BranchAction create -Name feature -Scope product -Approve
devkit sync -Path C:\dev\my-project -SyncAction branch -BranchAction switch -Name feature -Scope workspace -Approve
devkit sync -Path C:\dev\my-project -SyncAction merge -Scope product -ProductCommit <sha> -Approve
devkit sync -Path C:\dev\my-project -SyncAction cherry-pick -Scope workspace -ProductCommit <sha> -DevkitCommit <sha> -Approve
devkit sync -Path C:\dev\my-project -SyncAction fetch -Scope product -Remote origin -Approve
devkit sync -Path C:\dev\my-project -SyncAction pull -Scope devkit -Remote private -Branch main -Approve
devkit sync -Path C:\dev\my-project -SyncAction push -Scope workspace -ProductRemote origin -DevkitRemote private -ChildRemote app=origin -Branch main -Approve
devkit sync -Path C:\dev\my-project -SyncAction rebase -Scope product -RebaseOnto main -ConfirmHistoryRewrite -Approve
```

| Option | Default | Meaning |
|---|---|---|
| `-SyncAction` | `status` | `status`, `adopt`, `reset`, `uncommit`, `commit`, `branch`, `merge`, `cherry-pick`, `fetch`, `pull`, `push` or `rebase` |
| `-Scope` | none | Required for `reset`/`uncommit`/`branch`/`merge`/`cherry-pick`/`fetch`/`pull`/`push`/`rebase`: `product`, `devkit` or `workspace`; rejected by `commit` |
| `-To` | none | Required for `reset`/`uncommit`: full 40-character commit id or workspace checkpoint id |
| `-Message` | none | Required non-empty message for `commit`; shared by every affected repository and never stored |
| `-BranchAction` | none | Required for `branch`: `create` or `switch` |
| `-Name` | none | Required for `branch`: local branch name |
| `-From` | none | Optional full 40-character local commit id for `branch create`; rejected by `switch` |
| `-ProductCommit` | none | Required full 40-character local commit id for `merge`/`cherry-pick` scopes `product` and `workspace`; rejected otherwise |
| `-DevkitCommit` | none | Required full 40-character local commit id for `merge`/`cherry-pick` scopes `devkit` and `workspace`; rejected otherwise |
| `-ChildCommit` | none | Optional `<id>=<40-character commit id>` (comma separated) for `merge`/`cherry-pick` scope `workspace`; each id must be a configured child recorded as affected |
| `-Remote` | none | Required configured Git remote for `fetch`/`pull`/`push` scopes `product` and `devkit`; rejected by other scopes and actions |
| `-Branch` | none | Required remote branch for `pull`/`push`, matching each affected checked-out branch; rejected by `fetch` |
| `-ProductRemote` | none | Required product remote for scope `workspace` `fetch`/`pull`/`push` |
| `-DevkitRemote` | none | Required private `.devkit` remote for scope `workspace` `fetch`/`pull`/`push` |
| `-ChildRemote` | none | `<id>=<remote>` map (comma separated) for scope `workspace` `fetch`/`pull`/`push`; one remote per affected configured child |
| `-RebaseOnto` | none | Required branch, tag or commit id for `rebase`; resolved separately in each affected repository and never a remote reference |
| `-ConfirmHistoryRewrite` | off | Required together with `-Approve` for `rebase`; acknowledges that existing commit ids change; rejected by every other action |
| `-PreserveLocal` | off | Required for `reset`/`uncommit`: snapshot and restore local files and link definitions; rejected by `commit`, `branch`, `merge`, `cherry-pick`, `fetch`, `pull`, `push` and `rebase` |
| `-Approve` | off | Approve adoption, reset, uncommit, commit, branch, merge, cherry-pick, fetch, pull, push or rebase after review |

### Read-only status

`status` reports:

- The latest checkpoint commit, or `none`.
- Each repository ID, kind, branch, HEAD and project-relative path.
- Separate staged and unstaged tracked state, in-progress operation state and
  the root gitlink pin for each configured submodule.
- The recorded schema 3 inventory digest and read-only live inventory
  differences, including missing, new-unregistered, drift, wrong-class,
  product-violation and unclassified entries.
- One workspace state and a recovery hint. States are `paired`, `unpaired`,
  `external-change`, `dirty`, `operation-in-progress`, `ambiguous` and
  `pin-drift`.

Status does not refresh the inventory, write files or change Git refs; scoped
Git reads never rewrite a repository index. Product
and child checks use their configured line-ending behavior. Root checks ignore
submodule worktree dirt because each configured child is inspected directly;
gitlink HEAD differences remain visible. Duplicate repository IDs are config
errors, and a Git repository with an unresolved or unborn HEAD produces an
actionable error instead of a checkpoint.

Live inventory differences remain visible even when the recorded HEADs and
manifest digest are `paired`. Review them with `devkit inventory -InventoryAction
status`; scanning and committing a revised manifest are separate operations.

### Approved current-state adoption

For a non-paired state, `adopt` requires `-Approve`. It refuses staged or
unstaged tracked changes, merge/rebase/cherry-pick/revert operations, ambiguous
repository identities and submodule pin drift. An already paired adoption is a
no-op and writes nothing.

An approved adoption appends a schema 1 `checkpoint.json` commit to
`refs/devkit-sync/state` in the independent `.devkit` repository. The checkpoint
records the `adopt` operation, UTC timestamp, parent checkpoint, product and
child branches and HEADs, submodule pins, private DevKit branch and HEAD, and
inventory manifest path and SHA-256. The commit parent and checkpoint `parent`
both identify the previous metadata checkpoint.

Metadata is built with a unique temporary file and alternate index under the
ignored `.devkit/sync/` directory. It is stored as `checkpoint.json` in the
metadata tree, not in a working branch. A compare-and-swap ref update refuses to
replace a concurrent checkpoint, temporary files are cleaned up, and an existing
user-owned `.devkit/checkpoint.json` is left untouched.

Adoption anchors only current state. It does not manufacture mappings for older
history, create empty counterpart commits, move branches, rewrite history,
change agent definitions or move submodule pins. A direct Git commit, reset or
branch change is reported as `external-change`; review it and adopt only if it
is intentional. DevKit never silently reverses that operation.

### Approved scoped reset and uncommit

`reset` and `uncommit` require `-Scope`, `-To`, `-Approve` and
`-PreserveLocal`; there are no defaults. Missing `-Scope` or `-To` exits `1`.
When approval or local preservation is missing, DevKit validates the request
read-only, prints the planned action, scope, target, affected repository
branches, current-to-target HEADs and local snapshot coverage without local
values, and exits `3` before any write. Usage, mapping and unavailable-target
errors remain distinct from that approval refusal. No remote is contacted and
no absent target is fetched.

Both actions refuse an unsafe workspace with exit `4`: no existing checkpoint,
dirty tracked worktrees, merge/rebase/cherry-pick/revert in progress, ambiguous
repository identities, detached or unresolved Git branches, existing submodule
pin drift or unusable targets.

`-To` is a full 40-character commit id that must resolve locally:

- `product` targets a commit in the product repository; `devkit` targets a
  commit in the private `.devkit` repository. The commit must be an ancestor of
  the target branch HEAD. For `product`, each configured submodule's root
  gitlink at the target must match that child's current HEAD; reset refuses to
  strand a different pin.
- `workspace` targets a local schema 1 metadata checkpoint commit id. DevKit
  first reads the checkpoint metadata, then requires it to be an ancestor of
  the current `refs/devkit-sync/state` commit. Recorded product, child and
  private branches must match current branches, the repository ID set must
  match config without missing or duplicate mappings, and each recorded commit
  must exist locally and be an ancestor of that repository's HEAD. Recorded
  submodule pins must equal child HEADs and match the target product root
  gitlinks. An absent object, pre-adoption or non-checkpoint commit, incomplete
  metadata and a working-branch commit id are refused as workspace target
  errors.

Before mutation, DevKit acquires `.devkit/sync/operation.lock`, re-reads the
workspace and metadata checkpoint, and refuses with exit `4` and no files
changed if a branch HEAD, repository mapping or metadata checkpoint changed
while acquiring the lock.

Both actions first write a local snapshot to temporary staging. The snapshot
records local tool overlays (`profile/tools/`), `config.local.json`,
`reports/git.log`, and mount and recorded collected-source link definitions
without local values. External dataset content is never followed, enumerated or
copied. Tracked tool templates are not snapshotted; reset restores them with
the rest of the private repository history, while `-PreserveLocal` restores the
ignored overlays. On success the snapshot is promoted to
`.devkit/backups/sync-<id>/` with `manifest.json`.

`reset` hard-resets only the selected repositories: `product`, `devkit`, or the
configured children, product and private repository for `workspace` in that
order. It restores the local snapshot, then runs `setup` without repeating
real-folder tool migration, inventory `verify` and validation. A real tool
directory still requires its explicit owner migration; reset refuses it and
rolls back rather than migrating implicitly. Reset refuses to finish while
setup or validation leaves tracked changes, and workspace reset must reproduce
the target checkpoint inventory digest. On success it appends a schema 1
checkpoint with `operation=reset`, `scope`, `target`, the restored HEADs and
the inventory digest, reports `State: paired`, and prints the operation, scope,
target and backup path.

`uncommit` soft-resets only the selected repositories to the target commits.
The former committed content stays staged, local files are restored, and setup,
inventory verify and validation are skipped. It appends an audit checkpoint
with `operation=uncommit` and reports `State: dirty` with staged changes so the
user can review, edit, commit or stash them. DevKit does not regenerate tracked
inputs or create a working-branch commit.

If a reset or uncommit fails after mutation begins, DevKit restores only the
repositories changed or touched by this operation to their original HEADs using
expected-old checks where applicable, restores the local snapshot, reverts a
newly written metadata ref with an expected-old check and exits `4` with
rollback status and the retained backup path. Unchanged repositories are
skipped. An incomplete rollback names each affected repository, the failed step
and the retained backup, and does not hide partial state. A lock at
`.devkit/sync/operation.lock` serializes sync mutations; review and remove a
stale lock only when no sync operation is running.

### Approved local branches

`branch` creates or switches local branches. It requires `-BranchAction`,
`-Name` and `-Scope`; there are no defaults. `create` accepts an optional
`-From` full 40-character local commit id, and `switch` rejects `-From`.
`branch` rejects `-Message`, `-To` and `-PreserveLocal`. Without `-Approve`,
DevKit validates the request read-only, prints the plan (action, scope, name,
source commit for create, checkpoint, affected repository branches,
current-to-target HEADs and metadata intent) and exits `3` before any write.

`-Name` must not start with `-`, must pass `git check-ref-format --branch` and
must be a valid local branch reference. For `workspace`, affected repositories
are configured children, product, then private `.devkit`; `product` and
`devkit` affect only that repository.

`create` creates the local branch with `git update-ref refs/heads/<name>
<target> <zero>` using an expected zero old value. The target is the current
HEAD by default or `-From`, which must resolve to that exact full commit id
locally. It creates no remote-tracking branch, changes no current branch, index
or worktree, writes no metadata and reports the unchanged workspace state.

`switch` requires the branch to exist locally in every affected repository.
DevKit sets HEAD with `git symbolic-ref HEAD refs/heads/<name>` and updates the
index and worktree with `git read-tree --reset -u <name>`, so client-side hooks
and project binaries are never executed. After all switches succeed it appends
a schema 1 metadata checkpoint with `operation=branch`, the scope and
`target=<branch>`, then reports the resulting state. It creates no commit, does
not delete pre-existing branches, moves no pin and contacts no remote.

Both actions refuse with exit `4` and no files changed for dirty tracked
worktrees, merge/rebase/cherry-pick/revert in progress, detached or unresolved
Git HEADs, ambiguous repository identities, existing submodule pin drift, an
existing branch for `create`, a missing branch for `switch` or an invalid name.
Before mutation, DevKit acquires `.devkit/sync/operation.lock` and revalidates
the plan, metadata, repository mappings and branch targets; a concurrent change
exits `4` with no files changed. If a create or switch fails after mutation
begins, branches created by that failed operation are removed or the previous
symbolic ref and tree are restored in reverse order with exit `4`, metadata is
left unchanged and the exact partial state is reported.

### Approved selective commits

`commit` creates working-branch commits only in repositories with staged
tracked changes. It accepts no `-Scope` or `-PreserveLocal`, takes no snapshot,
does not reset worktrees and never moves submodule pins. `-Message` is required
and non-empty; the same message is used for every affected repository and is
never stored in checkpoint metadata. Without `-Approve`, DevKit validates the
request read-only, prints the plan (action, message, affected repository IDs,
branches, current HEADs, staged tree IDs, metadata intent and expected state)
and exits `3` before any write.

Selection is by staged tracked changes only: product changes commit the product
repository; child changes commit only that child and leave the root gitlink
untouched; `.devkit` changes commit only the private repository; product plus
private changes create coordinated commits with the shared message. Unaffected
repositories are not committed and may stay dirty. The reported state is
`pin-drift` after a child-only commit that leaves the root pin behind, `dirty`
when an unaffected repository is dirty, and `paired` otherwise.

`commit` refuses with exit `4` and no commits created for: no staged changes,
an affected repository with unstaged tracked changes or a staged tree equal to
its parent tree (empty commit), staged gitlink changes for configured children,
missing checkpoint, merge/rebase/cherry-pick/revert in progress, detached or
unresolved branches, duplicate repository IDs and existing submodule pin drift.
DevKit does not inspect Git identity; when none is configured, Git fails the
commit object creation with its own error and no commits are created. A
child-only commit may report `pin-drift`; it never moves the root pin.

Before creating commit objects, DevKit acquires `.devkit/sync/operation.lock`
and revalidates metadata, HEADs, branches, mappings, pins and staged tree IDs;
any concurrent change exits `4` with no files changed. It then runs setup
without real-folder migration (`-NoToolMigration`), inventory verification and
ordinary validation. If those change tracked files in any workspace repository,
commit stops before creating commits and asks the user to stage or revert them.
Commit objects are created with `git commit-tree`; client-side commit hooks,
signing hooks and project binaries are never executed. Ref updates use
expected-old checks in configured-child, product, private order, then each
affected index and worktree is synchronized to the new commit.

A successful commit appends a schema 1 metadata checkpoint with
`operation=commit`, empty `scope` and `target`, and a `commits` array of `id`,
`previous` and `head` entries, then reruns inventory verification and
validation, verifies the expected state, and prints the old and new HEADs, the
metadata commit and the state. If a failure occurs after a ref update, DevKit
reverses updated refs with expected-new checks, restores saved indexes and
tracked worktree content, reverts newly written metadata with compare-and-swap
and exits `4` with the exact partial state. An incomplete rollback names each
repository, whether its ref, index and content were restored, the metadata
state and retained index backups under
`.devkit/backups/sync-commit-<id>/`. Successful or completely rolled-back
operations remove transient commit backups.

Missing approval exits `3`. Unsafe state, invalid, incomplete or unavailable
target, failed setup or validation, concurrent change under the lock, commit
refusal and rollback exit `4`. Other usage and config errors exit `1`.

### Coordinated merge and cherry-pick

`merge` and `cherry-pick` apply one approved local source commit per affected
repository. Product scope takes only `-ProductCommit`, devkit scope takes only
`-DevkitCommit`, and workspace scope requires both plus optional
`-ChildCommit <id>=<sha>` entries (comma separated for multiple children).
They accept no `-To`, `-Message` or `-PreserveLocal`, create no snapshot, do
not reset worktrees, run no hooks, contact no remote and never resolve a
conflict themselves. Without `-Approve`, DevKit validates the request
read-only, prints the plan (action, scope, source commits, checkpoint,
affected repository role/kind/branch/HEAD/source, metadata intent) and exits
`3` before any write.

Scope must match the repositories recorded by the latest checkpoint: a
`commit` checkpoint contributes its `commits` entries, a `merge` or
`cherry-pick` checkpoint contributes its `affected` entries. A checkpoint
that records no linkage, records both lists, records a list under another
operation, or names unknown or duplicate repository ids refuses with exit `4`.
A product-only change has no private counterpart and a private-only change
has no product counterpart, so a single-repo linkage refuses the other scope;
workspace scope requires the linkage to include both product and devkit, and
every `-ChildCommit` id must exactly equal a checkpoint-affected configured
child (missing, extra or unknown ids refuse).

Every supplied commit must be a full 40-character id (case-insensitive,
normalized to lowercase) that resolves locally to that exact commit and is an
ancestor of the repository HEAD or reachable from a local branch or tag;
missing, dangling and remote-only sources refuse with exit `4`. Preflight
refuses with exit `4` any dirty tracked worktree (submodule drift excluded and
reported separately), merge/rebase/cherry-pick/revert in progress, detached or
unresolved HEADs, ambiguous repository identities, existing submodule pin
drift and a missing checkpoint, and it refuses a workspace mapping that is
duplicated or has unresolved HEADs.

Before mutation, DevKit acquires `.devkit/sync/operation.lock`, rebuilds and
compares the full plan (checkpoint, repository mappings, branch targets,
source commits and trees); any concurrent change exits `4` with no files
changed. Affected repositories are applied in configured-child, product,
private order with `git merge --no-edit --no-verify --no-gpg-sign --no-stat`
or `git cherry-pick --no-edit --no-gpg-sign`; client-side hooks and signing
programs are never executed, worktree writes use the repository's configured
`core.autocrlf` like the user's own Git, and Git identity errors surface
unchanged.

On any conflict or failure after mutation begins, DevKit stops, aborts the
in-progress merge or cherry-pick in every touched affected repository and
restores every affected ref with expected-old/expected-new checks, every saved
index and every tracked worktree to the verified pre-operation state, in
reverse order. It never leaves one side committed while another is conflicted
and never auto-resolves unrelated conflicts. Metadata is written only after
every affected operation succeeds: a schema 1 checkpoint with
`operation=merge` or `operation=cherry-pick`, the scope, `target` (the source
commit, or `id=commit` in apply order for workspace scope) and an `affected`
array of `id`, `previous`, `head` and `source` entries. Success verifies the
resulting state (`paired`, or `pin-drift` when a child moved ahead of an
existing root gitlink), prints each branch transition, the metadata commit and
the state, and removes the transient staging and lock.

An incomplete rollback reports `Rollback incomplete.`, names each repository
with its ref/index/worktree/verification state and any in-progress markers,
the metadata state, the errors and the retained backup under
`.devkit/backups/sync-merge-<id>/` (or `sync-cherry-pick-<id>/`) with a
`rollback.txt` report. Successful or completely rolled-back operations remove
transient state. Missing approval exits `3`; usage errors exit `1`; safety,
linkage, scope, source and recovery failures exit `4`.

### Coordinated fetch, pull and push

`fetch`, `pull` and `push` exchange Git refs with explicitly named configured
remotes. There is no implicit default remote, no shared remote assumption and
no credential storage; remote privacy and credentials remain owner
responsibilities. These actions accept no `-To`, `-Message`, `-BranchAction`,
`-Name`, `-From`, `-ProductCommit`, `-DevkitCommit`, `-ChildCommit` or
`-PreserveLocal`; the remote options are rejected by every other sync action
and by `status`/`adopt`. `-Scope` is required: `product` and `devkit` take one
`-Remote <name>`, while `workspace` rejects `-Remote` and instead requires
`-ProductRemote <name>`, `-DevkitRemote <name>` and one
`-ChildRemote <id>=<name>` per affected configured child (comma separated for
multiple children). Remote names must match `[A-Za-z0-9][A-Za-z0-9._-]*` and
configured child ids must be unique configured children (missing, unknown,
product/devkit, duplicate or malformed entries refuse with exit `4`). Remote
URLs containing user information, credentials, control characters or a
disallowed transport refuse with exit `4` without echoing the raw URL; all
displayed URLs are redacted. `-Branch` is required for `pull` and `push` and
must be a valid branch name, checked out in every affected repository;
`fetch` rejects `-Branch`.

Without `-Approve`, DevKit validates the request read-only, prints the plan
(remote repository ids, remote names, redacted URLs, branches, expected
commits, ordered updates and metadata intent) and exits `3` before writing or
updating anything.

- `fetch` targets the selected single repository for `product`/`devkit`, or
  every configured Git/submodule child, product and private repository for
  `workspace`. It lists remote heads read-only, then fetches with
  `--no-tags --no-write-fetch-head --no-recurse-submodules` and
  `+refs/heads/*:refs/remotes/<remote>/*`. Only remote-tracking refs change;
  local branches, private branches and metadata stay untouched and fetch
  never merges. It reports each changed remote-tracking ref and branch drift
  (`same`, `ahead`, `behind`, `diverged`, `local-missing`, `remote-missing`)
  with `Metadata: unchanged`.
- `pull` targets the repositories recorded as affected by the latest
  checkpoint linkage (`commits` after `commit`, `affected` after
  `merge`/`cherry-pick`) and requires the scope to match that linkage.
  `workspace` requires the linkage to include product and devkit and one
  `-ChildRemote` for each checkpoint-affected child; missing, extra, unknown or
  unaffected child ids refuse. Every affected remote branch must exist. Pull
  fetches the remote heads into `refs/remotes/<remote>/*` and verifies each
  named remote branch at the planned commit, then applies the approved mapped
  merge through the coordinated merge engine using the fetched source refs.
  It holds `.devkit/sync/operation.lock` across fetch and merge, revalidates
  the full plan after locking, writes `operation=merge` metadata with
  `affected` linkage only after every affected merge succeeds, rolls back
  local merges on conflict or failure, and reports `Pull completed.` and the
  resulting state. It never merges implicitly, rebases, rewrites history or
  auto-resolves conflicts.
- `push` requires an existing checkpoint, workspace state `paired` and
  `-Branch` equal to each affected repository's checked-out branch.
  `workspace` scope uses the same checkpoint linkage and per-child remote-map
  rules as `pull`; `product` and `devkit` scope push that single repository
  without requiring an affected-repository linkage. Before any mutation it
  runs a dry-run non-force push for every ref and refuses with exit `4` when
  any update would require force; DevKit never force-pushes, force-deletes or
  force-rolls back. Updates run in documented order: configured children,
  product, private branch, then `refs/devkit-sync/state` on the private remote.
  Each ref is pushed with `--no-verify --no-follow-tags --recurse-submodules=no`
  and verified with `git ls-remote` before the next update; a new remote branch
  or metadata ref is allowed. `product` scope pushes only the product branch
  and leaves metadata unchanged; `devkit` scope pushes the private branch then
  metadata; `workspace` pushes affected children in configured order, product,
  private branch, then metadata. Success reports each ref update, metadata
  state and `State: paired`. On failure after any remote update, DevKit stops
  and reports exactly which remote refs succeeded, which failed and which were
  not attempted, plus recovery steps. Remote updates cannot be rolled back by
  DevKit and are never rolled back automatically.

Preflight refuses with exit `4` before any remote mutation when remotes are
missing, remote branches are missing for `pull`, tracked worktrees are
dirty, merge/rebase/cherry-pick/revert is in progress, HEADs are detached or
unresolved, repository identities are ambiguous or duplicated, submodule pin
drift exists, checkpoint linkage mismatches the scope, workspace state is not
`paired` for push, or any update would require force. Missing or invalid
options exit `1`; missing approval exits `3`; remote, credential, safety,
linkage and update refusals exit `4`.

### Approved history rebase

`rebase` replays the checked-out branch of every affected repository onto a
new base with `git rebase --onto <target> <merge-base> <branch>`. The target
comes from `-RebaseOnto` (a branch, tag or commit id) and is resolved
separately in each affected repository; unrelated histories are refused. The
plan reports, per repository, the original head, the replay range and the
commit count, and a count mismatch under the operation lock aborts before any
ref moves. `rebase` requires `-Scope`, `-Approve` and
`-ConfirmHistoryRewrite`; without either approval flag it prints the plan and
exits `3`. It refuses to run in unattended contexts: automation runtimes and
scheduled tasks must set `DEVKIT_UNATTENDED`, and a rebase request in such a
context is refused with exit `4` before planning.

Before the first ref moves, DevKit writes a backup ref
`refs/devkit-sync/backup/rebase-<operation>/<repoId>` at each original branch
head and saves each index. A conflict on any repository stops the operation,
aborts the interrupted rebase and rolls every touched repository back to its
original branch, index and worktree; checkpoint metadata is unchanged. The
same all-or-nothing rollback applies to any later failure, including a
metadata update failure. Backup refs are deleted only after every repository
rebases, verifies clean and the new `refs/devkit-sync/state` checkpoint
(operation `rebase`, with the previous and new head per repository) is
written and verified as `paired` or `pin-drift`. On failure the backup refs
remain with the original heads and are reported with recovery steps; restore
a repository only with a separate owner-approved operation and never force.

`rebase` never contacts remotes, never publishes, never force-pushes and
never resolves conflicts automatically; publishing rewritten history remains
a separate owner-approved operation.

## `skills`

Lists, installs, removes or checks catalogued skills.

```powershell
devkit skills list   -Path C:\dev\my-project
devkit skills add    -Path C:\dev\my-project -SkillId <id>
devkit skills remove -Path C:\dev\my-project -SkillId <id>
devkit skills status -Path C:\dev\my-project
```

| Option | Default | Meaning |
|---|---|---|
| `-SkillAction` | `list` | `list`, `add`, `remove` or `status` |
| `-SkillId` | empty | Catalog skill id for `add` or `remove` |
| `-Force` | off | Remove a mandatory skill |

Only `optional` catalog entries can be added. A `mandatory` skill installs
during `setup` and needs `-Force` to remove it. `status` compares the lock hash
with installed content and reports `ok`, `missing`, `drift`, `unlocked`,
`update` or `orphaned`. `status` shows the resolved release tag for a
release-tracked skill.

A catalog entry with `"release": "latest-stable"` resolves the highest stable
SemVer tag of its source at install time; `devkit skills add` re-resolves a
newer release for an installed release-tracked skill, and `setup` upgrades a
mandatory release-tracked skill when a newer stable tag exists. A source that
cannot be reached keeps the installed content and reports a warning; a source
without stable release tags falls back to the entry's pinned commit SHA.

Installed content lives in `.devkit/skills/<id>/` and is ignored. `lock.json`
records the source, resolved ref, resolved release tag and tree hash; DevKit
does not commit it automatically.
User-managed extension state under `extensions/` is preserved across a
reinstall.

`skills` takes no `-Approve` flag. An agent applies the configured `git.mode` to
`add` and `remove`: `manual` prints the command, `ask` asks once before running
it, and `auto` runs routine changes without asking.

## `update`

Updates a portable engine from the system runtime. It is portable-only.

```powershell
devkit update -Path C:\dev\my-project
devkit update -Path C:\dev\my-project -Force
```

| Option | Default | Meaning |
|---|---|---|
| `-Force` | off | Allow a downgrade when the source runtime is older |

The source is `DEVKIT_RUNTIME_ROOT` when set, otherwise the installed runtime at
`<drive>:\roms\devkit`. A same-version source is a no-op. An older source is
refused unless `-Force` is passed. Version ordering follows SemVer 2.0.0
precedence: prerelease identifiers compare numerically or lexically as
specified, a release is newer than its prereleases, and `+build` metadata is
ignored. A newer source is staged in
`.devkit/engine.new`, activated as `.devkit/engine`, and followed by the new
engine's `setup -SkipValidate`. Setup resolves and validates tracked tool
templates, so an invalid template tree fails the update before any generated
content changes, and the previous engine and config version are restored.

Project state (`config.json`, `private/`, `skills/`, `reports/`, `profile/`) is
not overwritten by the engine swap. `update` takes no `-Approve` flag; an agent
applies `git.mode` before running it.

## `report`

Writes a sanitized local report for the `devkit-core` maintainer, lists local
reports, or sends a report after approval.

```powershell
devkit report -Path C:\dev\my-project -ReportKind capability-gap `
  -ReportCommand git -ReportExitCode 4 -ReportReasonCode option-denied `
  -ReportCounts checks=1
devkit report -Path C:\dev\my-project -ReportAction list
devkit report -Path C:\dev\my-project -ReportAction send `
  -ReportPath C:\dev\my-project\.devkit\reports\<report>.md `
  -SendTarget remote -Approve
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
| `-Approve` | off | Confirm a local or remote send |

Reports are written to `.devkit/reports/` and are tracked by the DevKit
repository. They contain only:

- Schema, kind, timestamp and engine version.
- Command token and exit code.
- Reason code.
- Numeric counts.

Anything that does not match a lowercase token or `key=number` is replaced with
`unsupported`. Reports never contain project paths, project or repository names,
file paths, URLs, credentials, file contents or free-form text.

Creating a report is local only. Sending it requires `-Approve` and is a
separate user decision, for both `local` and `remote`:

- `local` copies the report to `maintainer.reportTarget`, or to
  `<maintainer.coreRepository>/reports/inbox` when no local target is set. It
  verifies the SHA-256 hash and refuses to overwrite a different report.
- `remote` uses `maintainer.reportRemote`, or an `http(s)`
  `maintainer.reportTarget`. When the target is still the packaged default, the
  runtime has a valid `reportRepo`, and `gh` is installed and authenticated,
  DevKit runs `gh issue create` and prints the issue URL. An overridden target,
  a missing `gh` or a failed `gh` call prepares a sanitized `.issue.md` body
  next to the local report and prints the URL for manual submission. Without
  `-Approve`, no network call is made.

If no target is configured, the project DevKit agent asks the user for the
`devkit-core` checkout path or issue URL and saves it in the config.

## `version`

Prints the runtime version. The packaged runtime reads `runtime.json`; a
non-packaged runtime falls back to `VERSION`. A core checkout refuses the
command.

## Exit codes

| Code | Meaning |
|---|---|
| `0` | Success |
| `1` | Usage, config or environment error; `doctor` found a failure |
| `2` | Validation failure |
| `3` | Approval required |
| `4` | Blocked by a safety or policy rule |
| `5` | Missing runtime dependency (Git or PowerShell) |
| other | Git passthrough for `devkit git` |

`validate` always uses `2` for a validation failure. Commands that require
Git exit `5` when Git is not installed (missing runtime dependency). A missing
approval or preservation gate exits `3` (`report send`, private
`prune`/`restore`, non-paired `sync adopt`, scoped sync
`reset`/`uncommit`, `sync commit`, `sync branch`, sync
`merge`/`cherry-pick` and `sync fetch`/`pull`/`push`), and a safety or policy
refusal exits `4` (private-data
rules, tracked-path and `-Force` guards, mandatory-skill removal, unsafe sync
adoption states, unsafe or failed sync
reset/uncommit/commit/branch/merge/cherry-pick and remote/credential,
linkage or non-force sync fetch/pull/push states). Usage, config and
environment errors remain `1`. The Git gateway passes through the Git exit
code for any other result.

## Typical workflow

```powershell
devkit init -Path C:\dev\my-project
# edit .devkit/config.json and .devkit/profile/AGENTS.md
devkit setup -Path C:\dev\my-project
devkit validate -Path C:\dev\my-project
devkit git -Path C:\dev\my-project -GitArgumentsJson '["status"]'
```

After changing the config, profile, context or engine version, run `setup` and
then `validate`.
