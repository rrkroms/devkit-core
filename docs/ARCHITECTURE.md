# Architecture

## Goals

DevKit is a project-local development toolkit packaged as a ROMS runtime:

- One `.devkit/` instance per project.
- No central registry of projects.
- The config is the only project input.
- Generated output is disposable and reproducible.
- Private data stays outside public repositories.
- The same engine supports plain folders, Git repositories, multi-repository
  workspaces and superprojects.

The engine ships as an `.rms` package and installs as the `devkit` command. A
project can use the installed system runtime or opt into a portable copy.

## Roles

The engine source tree has two roles. DevKit detects the role from the
filesystem:

| Role | Detected by | Allowed |
|---|---|---|
| Runtime | `runtime.json` beside the script | All runtime commands |
| Core | no `runtime.json`, but `src/Core/` exists | Core-only build and maintenance scripts; refuses runtime commands except `help` |

A runtime wins over a core checkout when both markers are present. A tree with
neither marker is rejected. The target project is not a role: commands resolve
it from `-Path`, which defaults to the current directory. A core checkout cannot
run `init`, `setup`, `validate`, `doctor`, `git`, `private`, `inventory`, `sync`,
`skills`, `update` or `version`.

## Repository layout

```text
devkit-core/
├── devkit.ps1              # Runtime CLI entry point
├── devkit.cmd              # Windows command wrapper
├── devkit-git.ps1          # Scoped Git gateway wrapper
├── VERSION                 # Engine version
├── src/
│   ├── DevKit.psd1         # Module manifest
│   ├── DevKit.psm1         # Module loader
│   ├── Lib/                # Paths, config, links, generator, Git, private, skills, update
│   ├── Commands/           # init, setup, validate, doctor, skills, update
│   └── Core/               # Core-only package builder and skill catalogue tooling
├── templates/
│   ├── AGENTS.core.md      # Core instructions prepended to every project
│   ├── project/            # Profile and context starters
│   ├── opencode/           # OpenCode base config
│   ├── openclaude/         # OpenClaude base config and routing example
│   ├── agents/             # Canonical agent folders: definitions and task context
│   ├── skills/catalog.json # Pinned skill catalogue
│   └── tools.json          # Packaged source tool registry
├── examples/               # Example configs
├── docs/                   # User documentation
└── tests/                  # Disposable integration tests
```

A packaged runtime adds `runtime.json` and `roms_package.json` at its root and
contains the payload only. `src/Core/` is never part of the package.

## Package

`src/Core/Build-Package.ps1` builds `build/devkit-<version>.rms` with the
official ROMS builder and verifies package parity. `VERSION` uses SemVer 2.0.0
and may carry a prerelease identifier such as `0.4.0-alpha.1`; version
comparisons follow SemVer precedence and ignore `+build` metadata.

`runtime.json` describes the runtime:

| Field | Meaning |
|---|---|
| `schema` | Runtime manifest schema, currently `1` |
| `name` | Package name, `devkit` |
| `version` | Runtime version copied from `VERSION` |
| `reportRemote` | Default issue URL, derived from the Git origin |
| `reportRepo` | Default GitHub `owner/repository`, derived from the Git origin |
| `files` | Payload files, excluding `runtime.json` and `roms_package.json` |

`roms_package.json` describes the ROMS package: name `devkit`, command
`devkit`, executable `devkit.cmd`, priority `100`, system dependencies `git` and
`powershell>=5.1`, and the payload files plus both manifests.

The package installs to `C:\roms\devkit` and creates the `devkit` shim under
`C:\roms\bin`. It has no hooks, environment variables or
post-install scripts.

## Engine modes

| Mode | Engine location | Selected by |
|---|---|---|
| System | `<drive>:\roms\devkit`, or `DEVKIT_RUNTIME_ROOT` | Default |
| Portable | `<project>/.devkit/engine/` | `engine.mode = "portable"` |

A system runtime serves any project and stores no engine copy in the project. A
portable engine serves only its owner project or a subdirectory of it; running
it against another project is refused.

Portable mode copies the payload and `runtime.json`, not `roms_package.json`.
`devkit update` refreshes a portable engine from the system runtime. The source
is `DEVKIT_RUNTIME_ROOT` when set, otherwise `<drive>:\roms\devkit`. A
same-version source is a no-op; an older source needs `-Force`. The update
stages the new engine in `.devkit/engine.new`, activates it as
`.devkit/engine`, runs its `setup -SkipValidate`, and restores the previous
engine and config version when setup fails. Project state is not overwritten.

## Runtime flow

### `init`

1. Resolve the project root.
2. Generate a project id and display name when they are omitted.
3. Create `.devkit/`, `.devkit/profile/` and `.devkit/profile/repos/`.
4. Copy the profile and context starters when they do not exist.
5. Write a schema 2 `.devkit/config.json`, including the maintainer defaults and
   tool enablement from `templates/tools.json`. Explicit init flags override only
   their own registry `defaultEnabled` values.
6. Copy the runtime payload and `runtime.json` into `.devkit/engine/` in portable
   mode.
7. Create `.devkit` as a Git repository with `.gitignore` and an optional
   initial commit. DevKit never writes or inspects a Git identity; Git uses the
   user's normal configuration and fails the commit with its own error when
   none is configured.
8. Add `/.devkit` to the parent repository's `.git/info/exclude` when the parent
   is a Git repository.

`init` does not install skills and does not generate the agent layer. The user
edits the config first.

### `setup`

1. Read and validate `.devkit/config.json`.
2. Resolve the engine, workspace and generated roots. Read the packaged
   `templates/tools.json`, apply explicit `tools.<id>` config overrides and
   refuse an enabled unknown tool ID. A real enabled tool root requires an
   explicit `-Force` migration into `.devkit/profile/tools/<id>/`; without it,
   setup stops before any change and prints the migration command.
   `-NoToolMigration` skips that refusal and leaves real tool folders
   untouched. Tracked tool templates under `.devkit/profile/tool-templates/`
   are validated for refused paths, links, names and content before any file
   changes.
3. Install every `mandatory` skill from the engine catalogue.
4. Ensure `.devkit` is a valid Git repository and restore its `.gitignore`.
5. Create the workspace root when configured.
6. Write `.devkit/generated/AGENTS.md` from the core template and project
   profile.
7. Write `.devkit/generated/WORKSPACE_CONTEXT.md` from the project context.
8. Clear and rewrite `.devkit/generated/agents/` from the canonical
   `templates/agents/<agent>/` folders, including generated task context, and
   remove the legacy `.devkit/generated/agent-context/` tree.
9. Back up and stage each approved real tool folder into its local-only profile
   overlay. Skip managed links and byte-identical generated agents or skills,
   but copy effective config content. Promote the staged overlay for this
   attempt; a later failure removes it and restores the original root.
10. Build `.devkit/generated/skills/` from installed skills, then neutral profile
    skills with their existing override order. Enabled tool overlays join only
    with byte-identical duplicates; conflicting content stops before the tree is
    cleared. Disabled overlays do not contribute.
11. Generate each enabled `.devkit/generated/tools/<id>/` from the registry:
    named config adapter (engine defaults, then the tracked tool template, then
    the local overlay), canonical, tracked-template and tool-scoped overlay
    agents, tracked-template and overlay entries, and one link or verified copy
    of the shared skills tree. Validate the replacement, verify a temporary
    root link, move the original into the backup and activate the link.
12. Write `.devkit/generated/tools.json` as output only, then link the generated
    files and tool directories into the workspace root. A root link already
    resolving inside `.devkit/generated/` is retargeted without `-Force`; other
    existing links still require it.
13. Remove stale generated tool folders, disabled managed root links and the old
    generated `opencode/` and `openclaude/` layout. Real disabled tool folders
    are left untouched.
14. Verify configured repositories and link each repository profile as
    `AGENTS.md`.
15. Link private docs and datasets and add their targets to local excludes.
16. Link each configured `link` folder at its target, validate each `manage`
    target, and add the target to the nearest Git exclude when requested.
17. Write `.devkit/state.json` with the config hash.
18. Refresh the unified private-data inventory in
    `.devkit/private/manifest.json`.
19. Run validation unless `-SkipValidate` is set or `-NoToolMigration` left real
    tool roots in place.

Generated directories are rebuilt on every `setup`. Links and regular files that
already match are left unchanged. Installed skill content is reproducible;
`skills/lock.json` is written but not committed automatically.

### `validate`

1. Read and validate the config.
2. Check the engine role, runtime payload, version and workspace root.
3. Check the generated files exist and contain the expected headers.
4. Check root links point to the generated files.
5. Check the generated OpenCode config has the expected default agent, `.env`
   deny and private-data rules.
6. Check the project DevKit repository is real, is not a link, has the required
   ignore entries and does not track ignored paths.
7. Check each repository exists and its `AGENTS.md` points to the profile.
8. Check private paths and their local excludes.
9. Check each configured folder: a `link` target points to its source, a
   `manage` target exists, and its Git exclude is present.
10. Check mandatory skills are installed and match their lock entries.
11. Recompute the config hash and compare it with `.devkit/state.json`.
12. Check collected lifecycle entries and schema 3 inventory structure. The
    separate `devkit inventory verify` command performs the strict live-state
    comparison.

Validation does not repair anything. It tells the user to run `setup` or
`setup -Force`. Uncommitted DevKit changes are reported as a warning. A
validation failure exits with `2`.

### `sync`

1. Resolve the product workspace, configured child repositories and independent
   `.devkit` repository without treating `.devkit` as a submodule.
2. Read each branch and HEAD, staged and unstaged tracked state, real Git-dir
   operation markers and root gitlink pins. Tracked state comes from
   `git status --porcelain` rather than `git diff`, and scoped Git invocations
   set `GIT_OPTIONAL_LOCKS=0`, so read operations never refresh or rewrite a
   repository index. Submodule discovery can report pin
   drift without relaxing setup or validation rules.
3. Read `refs/devkit-sync/state:checkpoint.json` and the recorded inventory
   digest. Compare the current inventory read-only and report any live
   differences without refreshing the manifest.
4. Report `paired`, `unpaired`, `external-change`, `dirty`,
   `operation-in-progress`, `ambiguous` or `pin-drift` and recovery hints.
   Status stops here without file, index or ref writes.
5. For adoption, refuse unsafe states and require `-Approve` for every
   non-paired checkpoint. Already paired state is a no-op.
6. Serialize a schema 1 checkpoint containing the operation, timestamp, parent,
   current repository state and inventory digest. Hash a unique ignored staging
   file into a blob and place it as `checkpoint.json` in an alternate-index
   tree; never overwrite a working-branch checkpoint path.
7. Create a metadata commit whose parent is the previous checkpoint and update
   `refs/devkit-sync/state` with an expected-old-value compare-and-swap. Clean
   temporary files and verify the resulting checkpoint against the captured
   workspace state.

For approved `reset` or `uncommit`, step 5 instead validates explicit `-Scope`
(`product`, `devkit` or `workspace`), full 40-character `-To`, `-Approve` and
`-PreserveLocal`. When approval or local preservation is missing, the
read-only plan (action, scope, target, affected branches, current-to-target
HEADs and snapshot coverage without local values) is printed before exit `3`;
no files or refs are written. Preflight refuses dirty trees, in-progress
operations, ambiguous identities, existing pin drift, detached or unresolved
branches and missing checkpoints. Product and private targets must be local
ancestor commits; product targets must not strand submodule pins. Workspace
targets are read as local schema 1 metadata checkpoints first, validated for
complete branches, repository mappings, child commits and matching root
gitlinks, and then required to be ancestors of the current metadata state; an
absent object, pre-adoption commit or incomplete mapping refuses distinctly.
A temporary snapshot records local tool overlays, local config, audit log and
link definitions without following external datasets. An exclusive lock
re-reads the workspace and metadata and refuses with no files changed when a
branch HEAD, mapping or checkpoint changed while acquiring it. Reset
hard-resets only the scoped repositories in configured-child, product, private
order, restores local content, runs setup without repeating real-folder tool
migration, inventory verify and validation, verifies the workspace inventory
digest, and promotes the snapshot to `.devkit/backups/sync-<id>/` before
appending `operation=reset` metadata. Uncommit soft-resets only the scoped
repositories, restores local content, skips setup and validation, and appends
`operation=uncommit` metadata with the expected `dirty` staged state. After
mutation begins, failure restores only changed or touched repositories with
expected-old ref checks where applicable, restores local content, reverts newly
written metadata with compare-and-swap, retains the backup and exits `4`.
Incomplete rollback names each affected repository and failed step. Metadata
commits remain append-only under `refs/devkit-sync/state`.

For approved `commit`, step 5 instead requires a non-empty `-Message` and
`-Approve`, with no `-Scope`, `-PreserveLocal`, snapshot or worktree reset.
Selection is by staged tracked changes only: product, configured child,
private, or coordinated product plus private, all using the shared message and
never moving a pin. The read-only plan lists action, message, affected IDs,
branches, current HEADs, staged tree IDs, metadata intent and expected state;
missing approval exits `3`. Preflight refuses no staged changes, unstaged
tracked changes in affected repositories, empty staged trees, staged child
gitlinks, missing checkpoint, in-progress operations, detached or unresolved
branches, duplicate IDs and existing pin drift. DevKit never inspects Git
identity; when Git has no configured identity, commit object creation fails with
Git's own error. The operation lock revalidates metadata, HEADs, branches, mappings,
pins and staged tree IDs; concurrent change exits `4` with no files changed.
Setup without real-folder migration, inventory verification and ordinary
validation run before any commit object is created; if they change tracked
files, commit stops and asks the user to stage or revert them. Trees and commit
objects come from `git commit-tree` with hooks and signing disabled, and the
message is never stored. Ref updates use expected-old checks in configured-child,
product, private order, each affected index and worktree is synchronized, and a
schema 1 checkpoint with `operation=commit`, empty `scope` and `target`, and a
`commits` array is appended. Post-commit inventory verification and validation
allow pin drift so a child-only commit can report `pin-drift`; expected state
is `pin-drift`, `dirty` for unaffected dirty repositories, or `paired`. Failure
after a ref update reverses updated refs with expected-new checks, restores
saved indexes and tracked worktree content, reverts new metadata with
compare-and-swap and exits `4`. Complete rollback removes transient backups;
incomplete rollback names each repository's ref, index and content state,
metadata state and retained index backups under
`.devkit/backups/sync-commit-<id>/`.

For approved `branch`, step 5 instead requires `-BranchAction` (`create` or
`switch`), a `-Name` that does not start with `-` and passes
`git check-ref-format --branch`, explicit `-Scope`, and no `-Message`, `-To` or
`-PreserveLocal`. `create` accepts an optional full 40-character local `-From`
commit id and rejects it on `switch`. The read-only plan lists action, scope,
name, source, checkpoint, affected repositories, branch and HEAD transitions
and metadata intent; missing approval exits `3`. Preflight refuses dirty
tracked worktrees, in-progress operations, detached or unresolved HEADs,
duplicate IDs, existing submodule pin drift, an existing branch for `create`, a
missing branch for `switch` and invalid names. Workspace scope orders
configured children, product, then private `.devkit`. An exclusive lock
revalidates the plan, metadata, mappings and branch targets before mutation.

`create` runs `git update-ref refs/heads/<name> <target> <zero>` with an
expected zero old value, changes no current branch, index or worktree, writes
no metadata and reports the unchanged state. `switch` sets HEAD with
`git symbolic-ref HEAD refs/heads/<name>` and updates the index and worktree
with `git read-tree --reset -u <name>` so no client-side hook or project binary
executes. After all switches succeed it appends a schema 1 checkpoint with
`operation=branch`, the scope and `target=<branch>` and reports the resulting
state. On failure after mutation begins, created branches are removed or the
previous symbolic ref and tree are restored in reverse order with expected-old
checks, metadata stays unchanged and the exact partial state is reported.

For approved `merge` or `cherry-pick`, step 5 instead requires an explicit
`-Scope` plus one full 40-character local source commit per affected
repository: `-ProductCommit`, `-DevkitCommit` and optional
`-ChildCommit <id>=<sha>` entries for workspace scope, with no `-To`,
`-Message` or `-PreserveLocal`. Scope must match the linkage recorded by the
latest checkpoint (`commits` from a commit checkpoint, `affected` from a
merge/cherry-pick checkpoint); missing, ambiguous or mismatched linkage
refuses with exit `4`. Every source must resolve locally to that exact commit
and be an ancestor of the repository HEAD or reachable from a local branch or
tag. The read-only plan lists action, scope, sources, checkpoint and each
affected repository's role, kind, branch, HEAD and source; missing approval
exits `3`. Preflight refuses dirty tracked worktrees, in-progress operations,
detached or unresolved HEADs, ambiguous identities, existing submodule pin
drift and a missing checkpoint. The operation lock rebuilds and compares the
whole plan before mutation; a concurrent change exits `4` with no files
changed. Affected repositories run `git merge` or `git cherry-pick` with
prompts, editors, hooks and signing disabled and the repository's configured
`core.autocrlf` honored for worktree writes, in configured-child, product,
private order. Any conflict stops everything: in-progress operations are
aborted in every touched repository and every affected ref, saved index and
tracked worktree is restored in reverse order with expected-value checks;
nothing is auto-resolved and no side is left committed while another is
conflicted. Only after every affected operation succeeds does DevKit append a
schema 1 checkpoint with `operation=merge` or `operation=cherry-pick`, the
scope, the ordered `target` and an `affected` array, then verify `paired` or
`pin-drift`. An incomplete rollback names each repository's ref, index,
worktree and verification state, the metadata state and the retained backup
under `.devkit/backups/sync-merge-<id>/` (or `sync-cherry-pick-<id>/`) with
`rollback.txt`.

Approved coordinated fetch, pull and push use explicitly named configured
remotes resolved from each repository's Git config without storing
credentials. `fetch` lists remote heads and updates only
`refs/remotes/<remote>/*` with `--no-tags --no-write-fetch-head
--no-recurse-submodules`, reporting drift without merging. `pull` holds the
operation lock across the fetch and the Phase 8 mapped merge, permits only
the explicitly fetched remote-tracking refs as sources and records merge
metadata with affected linkage only after all merges succeed. `push` requires
paired state, dry-runs non-force updates first, then publishes affected
children, product, private branch and finally `refs/devkit-sync/state`,
verifying each ref with `ls-remote`. Partial publication reports succeeded,
failed and unattempted refs; remote updates are never rolled back or forced.
Remote URLs with credentials, user information, control characters or
disallowed transports are refused and displayed URLs are redacted.

Approved `rebase` is the only history-rewriting action. It replays the
checked-out branch of every affected repository with
`git rebase --onto <target> <merge-base> <branch>`, where `-RebaseOnto` is
resolved separately per repository and unrelated histories are refused. The
plan reports the replay range and commit count per repository and is
revalidated under the operation lock; a count mismatch aborts before any ref
moves. It requires `-Approve` plus an explicit `-ConfirmHistoryRewrite` and
refuses unattended contexts marked by `DEVKIT_UNATTENDED` before planning.
Backup refs `refs/devkit-sync/backup/rebase-<operation>/<repoId>` pin each
original head before the first ref moves; a conflict or later failure aborts
the interrupted rebase and rolls every touched repository back to its
original branch, index and worktree with the checkpoint unchanged, retaining
the backup refs for recovery. Only after every repository verifies clean and
the new `operation=rebase` checkpoint is written and `paired` (or
`pin-drift`) are the backup refs removed. Rebase never contacts remotes,
publishes, force-pushes or resolves conflicts automatically.

Status, adoption, approved commits and approved branch switches write only
approved private metadata and the selected branch refs of an approved
operation; branch create writes only the new local branch refs. Approved scoped
reset/uncommit and branch switches move only the named branch refs after local
preservation or preflight checks. Approved merges and cherry-picks move only
affected branch refs through Git's own merge machinery; fetch/pull/push contact
only explicitly named remotes and never store credentials. Sync never moves
submodule pins implicitly, rebases or rewrites history.

## Generated layer

```text
.devkit/
├── .git/                   # project DevKit repository
├── .gitignore              # tracked ignore rules
├── config.json             # tracked
├── profile/                # tracked
│   ├── AGENTS.md
│   ├── CONTEXT.md
│   ├── agents/             # optional neutral agents, OpenCode-only
│   ├── skills/             # optional neutral project skills
│   ├── repos/<id>/AGENTS.md
│   ├── tool-templates/<id>/ # tracked shared tool templates
│   └── tools/<id>/         # ignored local-only tool overlays
├── private/                # tracked private project data
├── skills/                 # installed catalog skills
│   ├── <id>/               # ignored, reproducible
│   └── lock.json           # tracked pin and tree hash
├── generated/              # ignored, disposable
│   ├── AGENTS.md
│   ├── WORKSPACE_CONTEXT.md
│   ├── secrets.example.env
│   ├── agents/
│   │   └── <agent>/
│   │       ├── AGENT.md
│   │       ├── AGENT.openclaude.md
│   │       └── <topic>.md
│   ├── skills/<id>/        # canonical installed and profile skills
│   ├── tools.json          # enabled tools and resolved generated paths
│   └── tools/<id>/
│       ├── <tool config>
│       ├── agents/<agent>.md
│       └── skills -> ../../skills
├── engine/                 # ignored portable engine
├── mounts/                 # ignored dataset mount points
├── sync/                   # ignored temporary checkpoint and commit staging
├── reports/                # *.md tracked; git.log ignored
├── state.json              # ignored
└── config.local.json       # ignored
```

`.devkit/generated/` is disposable. Delete it and run `setup` to rebuild.
`devkit validate` and `devkit doctor` fail when `.devkit/.git` is missing or
invalid; `devkit setup` repairs it.

The canonical `.devkit/generated/skills/` tree links the installed
`.devkit/skills/<id>/` trees and the project-authored
`.devkit/profile/skills/` trees. Every enabled tool's `skills` entry links that
one tree, with a complete-copy fallback validated by relative paths and file
hashes. The engine's `templates/skills/` directory holds only the catalogue, so
it is not linked. Enabled tool overlays under `.devkit/profile/tools/<id>/`
join the same canonical tree. Two different sources for one skill ID conflict;
identical duplicates collapse. A disabled tool's overlay remains on disk but
contributes nothing.

Overlay agents are tool-scoped and never inferred to be cross-tool compatible.
Neutral `.devkit/profile/agents/*.md` files retain their OpenCode-only behavior.
Nested overlay agent directories are preserved but not linked for discovery.
Other overlay entries, such as `command/` or `plugins/`, are linked into the
owning generated tool folder. The overlay is local-only and ignored through
`/profile/tools/`; it is never staged or committed by setup.

Tracked tool templates under `.devkit/profile/tool-templates/<id>/` are the
tracked counterpart of the overlay. Setup layers them between engine defaults
and local overlays, validates every tree up front, and refuses unknown tool
IDs, absolute or traversing paths, links out of the project or into reserved
managed paths, and secret-like names or content. Templates never define
`skills`, and a disabled tool consumes nothing. Promoting an overlay into a
template stays a manual reviewed copy.

`templates/tools.json` is the packaged source of tool structure;
`.devkit/generated/tools.json` is disposable output and never drives generation.
Source templates and the RMS package contain regular files, not links. Generated
links use normalized absolute targets, so moving a project requires rerunning
`devkit setup`.

Always-loaded context is the generated `AGENTS.md` and the selected agent
definition. Longer task procedures live one file per task area under
`.devkit/generated/agents/<agent>/`. `project-devkit` routes to `git.md`,
`private-data.md`, `inventory.md`, `sync.md`, `reports.md` and `setup.md` and
reads only the file for the current task. `setup` clears and rewrites this tree,
and `validate` rejects a missing or stale file.

## Project DevKit Git gateway

The project DevKit repository is owned by the `project-devkit` agent and
operated only through the Git gateway (`devkit git` or `devkit-git.ps1`). The gateway pins
`-C` to `<project>/.devkit`, clears inherited `GIT_*` overrides and disables
hooks, external diff, textconv, pager, GPG signing and fsmonitor.

Policy classes:

| Class | Examples | `manual` | `ask` | `auto` |
|---|---|---|---|---|
| Read | `status`, `log`, `diff`, `config --local --get` | run | run | run |
| Write | `add`, `commit -m`, `branch`, `tag -m` | print | approve | run |
| Destructive | `reset`, `clean`, `restore`, `rm`, `rebase`, `merge`, `--amend` | print | approve | approve |
| Remote | `push`, `pull`, `fetch`, `remote add` | print | approve | approve |
| Denied | `submodule`, `config --global`, `-C`, aliases, credential URLs, `ext::` | deny | deny | deny |

Approval is per invocation. A denial is never converted into an approval by
passing `-Approve`. The gateway writes an audit record to
`.devkit/reports/git.log` and, when `git.onLimit` is `report`, a sanitized
capability report on denial.

The gateway respects a user-managed remote. DevKit never configures a remote
and never pushes implicitly. An explicitly named configured remote is used
only by an approved `devkit sync -SyncAction fetch|pull|push` or through the
gateway after approval; credentials stay outside DevKit.

## Agents, skills and reports

Engine templates provide one preinstalled primary role:

- `project-devkit` is the default agent. It edits only `.devkit/**`, operates
  the DevKit Git gateway, installs or removes skills, updates portable engines,
  collects private data and creates reports. Its shell permissions deny
  everything except the DevKit CLI and the Git gateway. It is always primary,
  never a subagent.

`project-devkit` is the only preinstalled agent. Projects that want a coding
agent add one under `.devkit/profile/agents/`. `project-devkit` applies
the configured `git.mode` to `devkit update` and `devkit skills`; `-Approve`
stays scoped to `private`, non-paired sync adoption, approved scoped sync
reset/uncommit, approved sync branch actions, `report send remote` and the Git
gateway. Coordinated sync commits and product-scope sync branch actions are
product-owner workflows and are not delegated to `project-devkit`.

`project-devkit` keeps only identity, permissions, boundaries and the task
router in its always-loaded prompt. Git, private-data, inventory, sync, report
and setup procedures are generated task context and are loaded on demand. The `Static`
suite enforces the prompt size budget and router completeness.

Skills come from Git sources. A catalog entry pins a full 40-character commit
SHA and optionally sets `"release": "latest-stable"`. A release-tracked entry
resolves the highest stable SemVer tag (`v1.2.3`; prereleases excluded) from
the source at install time and during later `setup` runs, and falls back to the
pinned SHA when the source has no stable release tag. Installed content lives
in `.devkit/skills/<id>/`; `lock.json` records the source, resolved ref,
resolved tag and tree hash. The hash excludes user-managed extension data, so
installing an extension does not register as drift. When the source cannot be
reached for a release check, the installed content is kept and the check is
reported as a warning.

Reports are created locally in `.devkit/reports/` with `devkit report`.
They contain schema, kind, timestamp, engine version, command token, exit code,
reason code and numeric counts only. The default remote target is the packaged
`devkit-core` issue URL. With `-Approve`, a default target, a valid
`reportRepo`, and an authenticated `gh`, DevKit posts with `gh issue create` and
prints the issue URL. An overridden target or missing `gh` prepares a sanitized
`.issue.md` body and prints the URL for manual submission. Creating a report is
always local; sending is a separate user decision.

## Links and copies

- Directory links use a symbolic link when available and a junction otherwise.
- File links use a symbolic link when available. When file links are
  unavailable, generated files are copied instead.
- A copied file is valid only while its hash matches the generated source.
- `validate` accepts either a correct link or a byte-identical copy.
- Replacing a non-link path requires `-Force` and creates a backup first.

The engine never follows links while removing a tree. `Remove-DevKitTree`
removes reparse points as links, so removing `.devkit/generated/` cannot delete
engine templates through a directory junction.

`devkit private collect` moves accepted data into `.devkit/private`. A file gets
a file link back at its original path; a directory gets one entry-folder
junction. The operation stages the copy, verifies SHA-256 hashes, writes the
manifest, adds the local exclude and rolls back on failure. Default caps are
100 MiB per file and 500 MiB per operation; `-Force` bypasses them.

The same manifest is also the unified private-data inventory. Schema 3 keeps the
collected lifecycle `entries` and adds an `inventory` collection for ordinary
private tracked files and local-only metadata. `init` creates it, setup refreshes
it, and `devkit inventory scan|list|status|verify` manages it. Inventory scans
use live filesystem and Git state without following external links or reading
secret values. `inventory register` explicitly classifies arbitrary files and
may add local ignore/exclude rules, but never silently collects or commits them.
`devkit validate` checks structure; `inventory verify` performs the strict
live-state comparison. See `docs/INVENTORY.md`.

## Git excludes

DevKit writes local excludes through `git rev-parse --git-path info/exclude`.
It never adds private or generated paths to a tracked `.gitignore` in a product
repository.

Parent project root excludes:

```text
/.devkit
/.devkit/engine
/.devkit/generated
/.devkit/private
/.devkit/state.json
/.devkit/config.local.json
/AGENTS.md
/WORKSPACE_CONTEXT.md
/.opencode
/.openclaude
```

The whole `/.devkit` entry is required. The per-path entries are kept for
projects initialized before the DevKit repository existed.

Repository excludes:

```text
/AGENTS.md
```

Private docs, dataset targets and folder targets with `exclude` enabled are
added when they are inside the workspace root. External mounts need no exclude.

The `.devkit` repository has its own tracked `.gitignore`:

```text
/engine/
/generated/
/mounts/
/sync/
/state.json
/config.local.json
/backups/
/reports/git.log
/reports/*.tmp
/private/.staging/
/private/*.tmp
/skills/*/
```

Everything else in `.devkit` is eligible to be committed, including
`config.json`, `profile/`, `private/`, `skills/lock.json` and local `*.md`
reports. Installed skill content under `skills/<id>/` is reproducible and
ignored.

## State and hash

`.devkit/state.json` records:

- Schema version.
- Project id.
- Engine mode and version.
- Generation timestamp.
- Config hash.
- Link results.

The hash covers the project id, engine version, serialized config, profile and
context. `validate` recomputes it. A mismatch means the user changed an input
without running `setup`.

## Safety boundaries

- The engine never stores secret values.
- Tool templates are tracked private input: the engine never creates, modifies,
  deletes or commits them, and refuses to consume a template tree with
  secret-like names or content or unsafe paths or links.
- The engine never copies datasets.
- The engine never executes uploaded content or project binaries.
- The engine refuses to replace tracked or non-link paths without `-Force`.
- The engine refuses to remove non-link paths with the link remover.
- The engine does not move submodule pins implicitly. Approved sync reset and
  uncommit move only explicitly scoped branch refs after local preservation;
  approved sync commit moves only staged affected branch refs after lock
  revalidation; approved sync branch create writes only local branch refs and
  branch switch updates symbolic refs and worktrees without hooks or project
  binaries. They include rollback protection, never delete unrelated branches
  or create remote-tracking branches, never contact remotes and never rewrite
  history.
- Status, adoption, approved commits and approved branch switches read product
  and child state and write only the approved private
  `refs/devkit-sync/state` metadata history plus the selected local branch refs
  of the approved operation. Branch create writes no metadata.
- The engine never operates on a product repository through the DevKit Git
  gateway; its only Git scope is `<project>/.devkit`.
- The engine does not push, pull, fetch, rewrite history or change credentials
  without explicit approval. `manual` mode never runs writes.
- The engine creates sanitized reports locally; it never uploads or pastes a
  report without a separate user decision.
- The engine never auto-commits a skill lock or a command result. The user or
  agent commits through the gateway, or runs an approved selective sync commit
  after reviewing the read-only plan.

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
Git exit `5` when Git is not installed (missing runtime dependency). A command
that needs approval or preservation exits `3`; private `prune` and `restore`,
non-paired `sync adopt`, scoped sync `reset`/`uncommit`, `sync commit`,
`sync branch`, `report send` and the Git gateway use this code. A safety or
policy refusal exits `4`; this includes private-data source and destination
rules, tracked-path guards, `-Force` replacement guards, mandatory-skill
removal, unsafe sync adoption states and unsafe or failed sync
reset/uncommit/commit/branch states. Usage, config and environment errors
remain `1`. The Git gateway passes through the Git exit code for any other
result.

## Extensibility

- Add project agents in `.devkit/profile/agents/*.md`. They are linked into the
  generated OpenCode agents directory.
- Add engine agents in `templates/agents/<agent>/`: `AGENT.md` for OpenCode,
  `AGENT.openclaude.md` for OpenClaude, and one task-context file per task area.
  Route the context from the agent definition and keep the always-loaded prompt
  lean.
- Add project skills in `.devkit/profile/skills/<id>/`. They are linked into the
  generated skills directories.
- Add repository profiles in `.devkit/profile/repos/<id>/AGENTS.md`.
- Keep engine-level templates generic. Product-specific rules belong in the
  project profile, not in the engine.
