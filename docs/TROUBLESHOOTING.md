# Troubleshooting

## `devkit` is not recognized

DevKit is installed by the ROMS package installer:

```powershell
roms install .\build\devkit-<version>.rms
devkit version
```

The installer puts the runtime at `C:\roms\devkit` and the `devkit` shim under
`C:\roms\bin`. Open a new terminal after installing. If `C:\roms\bin`
is not on `PATH`, call `C:\roms\devkit\devkit.cmd` directly:

```powershell
C:\roms\devkit\devkit.cmd version
```

A portable project can run its own engine:

```powershell
C:\dev\my-project\.devkit\engine\devkit.ps1 version
```

## A core checkout refuses runtime commands

```text
This is the devkit-core authoring checkout. Runtime commands must run through the installed devkit command or a portable engine.
```

A core checkout is not a runtime. Build and install the package, or use an
installed or portable runtime. Only the core build scripts work from the
checkout.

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
devkit setup -Path C:\dev\my-project -Force
```

The old path is copied to `.devkit/backups/<timestamp>-<id>` in the project.
For links, the backup records the link path and target in `links.txt`.

## A real tool folder requires migration

An enabled real `.opencode` or `.openclaude` directory is user input, not
disposable generated output. Review the planned change without modifying it:

```powershell
devkit setup -Path C:\dev\my-project -DryRun
```

Then approve the staged migration explicitly:

```powershell
devkit setup -Path C:\dev\my-project -Force
```

Without `-Force`, setup stops before changing files. If the folder is tracked,
untrack it with the reported `git rm --cached` command first. Migration backs up
the complete folder, preserves user content in
`.devkit/profile/tools/<tool-id>/`, validates a temporary replacement link and
then swaps the root. A failure removes the new overlay and restores the original
real folder. Retained backups are under `.devkit/backups/`.

An existing overlay destination is never merged or overwritten. Move
`.devkit/profile/tools/<tool-id>/` aside or reconcile it before rerunning. The
overlay is local-only and must stay ignored by `/profile/tools/`.

`devkit setup -NoToolMigration` skips real-folder migration without refusing
and leaves real folders untouched. It prints `Skipped real tool-folder
migration: <root>` and skips automatic validation while real tool roots remain;
`-DryRun` prints `Migration skipped`. Ordinary setup without `-NoToolMigration`
still refuses without `-Force`, and reset still refuses real tool folders.

## Overlay agent or skill conflicts

An overlay agent may not replace a different definition with the same filename,
and an overlay skill may not replace different content with the same ID. Setup
stops instead of choosing a silent override. Keep only one source, or make the
duplicates byte-identical so they collapse safely.

Overlay agents belong only to their owning tool. Overlay skills are shared by
all enabled tools, so two tools cannot provide different content for one skill
ID. A disabled tool's overlay remains on disk but does not contribute agents or
skills. See `docs/COMMANDS.md` for config and arbitrary-entry preservation.

## Setup refuses a tracked tool template

Tracked templates under `.devkit/profile/tool-templates/<tool-id>/` are
validated on every setup, including `-DryRun`, before any file changes. Setup
exits `4` and names the refused file when a template tree contains an unknown
tool ID, an absolute or `..` path, a link out of the project or into a reserved
managed path, a secret-like name or content, or a `skills` directory. Fix the
named file, or move shared skills to `.devkit/profile/skills/`, and rerun
setup. `devkit validate` reports the same refusals with exit `2`.

An agent or entry conflict between a template, an overlay and an existing
canonical definition is resolved the same way as overlay conflicts: keep one
source or make the duplicates byte-identical so they collapse. A disabled tool
consumes no template, but its template tree is still validated. Approved sync
reset restores tracked templates with the private repository history, while
`-PreserveLocal` keeps the ignored overlays; uncommitted tracked template
changes stop reset through the clean-worktree preflight. Commit or revert them
first.

## Config expects a different engine version

`init` and `update` record the running runtime version. A project whose config
version differs from the installed system runtime still opens; `setup` and
`validate` warn. Install the expected runtime with `roms install`, or update a
portable project:

```powershell
devkit update -Path C:\dev\my-project
```

Do not hand-edit the installed runtime or `runtime.json`. A config version above
the installed runtime asks you to install a newer DevKit.

## Schema 1 config is rejected

```text
Unsupported config schema 1. DevKit has no earlier project data; run devkit init in a new directory.
```

There is no migration from schema 1. Create a new schema 2 project with `devkit
init` and copy over the profile and private data you want to keep. A config
newer than schema 2 asks you to install a newer runtime:

```powershell
roms install devkit:=<version>
```

## `validate` says the config changed

```text
Config, profile or engine changed since the last setup. Run devkit setup.
```

Run `setup` to regenerate the layer and refresh the hash. This is expected after
editing the config, the profile, the context or the engine.

## Files added to `.opencode` or `.openclaude` disappeared

Those directories are generated output. `setup` removes and rebuilds them, so
direct edits are lost. Put persistent tool-specific agents, skills, config and
other entries under `.devkit/profile/tools/<tool-id>/`. Neutral
`.devkit/profile/agents/*.md` files remain OpenCode-only; neutral skills under
`.devkit/profile/skills/` and enabled tool-overlay skills are shared. Existing
real tool folders can be migrated with `devkit setup -Force` as described above.

## Inventory reports missing, drift or unclassified files

Run `devkit inventory -InventoryAction status` to inspect the current difference
without changing files. `missing` means a recorded path disappeared;
`new-unregistered` means a live path is not recorded; `hash-drift` means source
content changed; `link-drift` means a link target changed;
`wrong-tracking-class` means the repository classification changed.

After reviewing and resolving the difference, run:

```powershell
devkit inventory -Path C:\dev\my-project -InventoryAction scan
devkit inventory -Path C:\dev\my-project -InventoryAction verify
```

`unclassified` means DevKit cannot prove the intended tracking class. Do not
publish it. Use `devkit private collect`, `inventory register`, an explicit local
exclude, a local-only path or an approved private commit. For example:

```powershell
devkit inventory -Path C:\dev\my-project -InventoryAction register `
  -InventoryPath notes/custom.md -InventoryTracking product-excluded
```

`product-tracking-violation` means a private candidate is already
product-tracked; untracking and any history cleanup is a separate owner decision.

## Sync reports an unpaired or changed workspace

Run read-only status and review the repository IDs, checkpoint, tracked state,
pins, inventory differences and hint:

```powershell
devkit sync -Path C:\dev\my-project -SyncAction status
```

- `unpaired` means no checkpoint has anchored the current state.
- `external-change` means a direct Git operation or inventory-manifest revision
  changed the recorded state. Adopt only an intentional current state, or use a
  separate owner-approved recovery workflow.
- `dirty` means staged or unstaged tracked content exists in the product, a
  configured child or `.devkit`. Commit or stash it first. Ignored local files
  are allowed.
- `operation-in-progress` means a merge, rebase, cherry-pick or revert must be
  finished or aborted first. Sync resolves real Git directories, including
  submodule `.git` files and linked worktrees.
- `ambiguous` means repository identities are not unambiguous. Duplicate IDs in
  config are rejected earlier as a config error; reconcile them before rerunning.
- `pin-drift` means a child HEAD differs from the root gitlink. Make an explicit
  owner decision about the child commit or root pin. DevKit never moves either
  one automatically.
- `paired` means current HEADs, branches, pins and the recorded inventory digest
  match the checkpoint. Live inventory differences are still printed and must
  be reviewed through the separate inventory workflow.

If the current state is intentional and clean, anchor it explicitly:

```powershell
devkit sync -Path C:\dev\my-project -SyncAction adopt -Approve
```

Adoption writes only append-only private metadata at `refs/devkit-sync/state`.
It creates no product or private working-branch commit and does not pair older
history. Missing `-Approve` exits `3`; an unsafe adoption state exits `4`.
Temporary metadata staging belongs under ignored `.devkit/sync/`; a user-owned
`.devkit/checkpoint.json` is not a metadata-ref file and is left untouched.

An unresolved or unborn Git HEAD exits `1` with an initial-commit or repair hint.
A plain non-Git workspace directory has no product HEAD and is reported as a
`directory`; the independent `.devkit` repository must still be valid.

## Sync reset or uncommit fails

Scoped reset and uncommit require explicit `-Scope`, `-To`, `-Approve` and
`-PreserveLocal`; there are no defaults. For example:

```powershell
devkit sync -Path C:\dev\my-project -SyncAction reset -Scope product -To <commit> -Approve -PreserveLocal
devkit sync -Path C:\dev\my-project -SyncAction uncommit -Scope workspace -To <checkpoint> -Approve -PreserveLocal
```

- `Pass -Scope` or `Pass -To` exits `1`. Supply `product`, `devkit` or
  `workspace` and the full 40-character target id.
- Missing `-Approve` or `-PreserveLocal` prints the plan (action, scope,
  target, affected branches and HEAD changes, snapshot roots, with no local
  values) and exits `3` before any write. Review status and the planned target
  before approving; never rely on a default scope or target.
- `Target commit is not available locally` or `Workspace checkpoint is not
  available locally` means Git cannot resolve the target object. Fetch it
  through an approved owner workflow first; DevKit never contacts a remote for
  reset or uncommit.
- `not a complete DevKit sync checkpoint` or `not a complete schema 1
  checkpoint` means the workspace target is missing, empty, invalid or lacks
  checkpoint metadata or an inventory digest. A pre-adoption commit or a
  working-branch commit is not a workspace checkpoint.
- `is not an ancestor of` means the target is outside the current branch
  history. Choose a reachable commit, or for workspace scope choose a schema 1
  metadata checkpoint reachable in `refs/devkit-sync/state`.
- Workspace target errors such as `Workspace target branches differ`,
  `repository mappings`, `mapping for repository ... is incomplete`, `root
  gitlink does not match` or `ambiguous pin` mean the checkpoint does not
  describe the current branch, config or child layout. Reconcile it explicitly;
  DevKit will not realign branches, children or pins during reset.
- `Product reset would leave submodule ... at a different pin` means a
  product-only reset would strand a child. Make an explicit child decision or
  use `-Scope workspace` with a checkpoint that records matching child targets.
- `Reset requires clean tracked worktrees`, `operation in progress`, `ambiguous
  repository identities`, `attached Git branches` or `existing submodule pin
  drift` are preflight refusals. Commit or stash tracked changes, finish the Git
  operation, reattach the branch, fix duplicate IDs or align pins first.
- `Another sync operation is active or left a lock` means
  `.devkit/sync/operation.lock` exists. Confirm no sync operation is running
  before removing a stale lock.
- `changed ... while acquiring the operation lock` means a branch HEAD,
  repository mapping or metadata checkpoint changed between planning and lock
  acquisition. No files were changed; review status and retry.
- `Real tool directories require explicit owner migration and are not migrated
  during reset` means reset will not migrate a real `.opencode` or
  `.openclaude` directory. Run the owner-approved `devkit setup -Force`
  migration first or move the real folder explicitly, then retry.
- `did not reproduce the target inventory digest` or `Post-reset setup or
  validation left tracked changes` means reset was rolled back. Inspect the
  printed backup path and the target checkpoint.
- A failed reset or uncommit reports `Rollback completed. Restored
  repositories: ...` or `Rollback completed. No repository refs or content
  needed restoration.` Only repositories changed or touched by the operation
  are restored and reported; unchanged repositories are skipped. `Rollback
  incomplete. Affected repositories: ... Failed: ...` lists each affected
  repository or failed step. The retained backup is under
  `.devkit/backups/sync-<id>/`; original HEADs and local content were restored
  and metadata was not advanced. Review the backup manifest before retrying.
  The manifest records local files and mount link definitions without copying
  external dataset content.
- `uncommit` intentionally ends `dirty` with `staged=True`: former committed
  content is staged for review. Edit, commit or stash it, then rerun `status`.

## Sync commit fails

`devkit sync -SyncAction commit -Message <message> -Approve` commits only
staged tracked changes in affected repositories and never moves pins or runs
hooks. Review the read-only plan printed without `-Approve`; missing approval
exits `3` with no files changed.

- `Pass -Message` exits `1`. Supply a non-empty message shared by every
  affected repository; do not pass `-Scope` or `-PreserveLocal`.
- `Commit requires at least one non-empty staged change`, `staged tree equal to
  its parent tree`, `unstaged tracked changes in affected repository` or
  `staged gitlink changes for configured children` are preflight refusals.
  Stage only the intended tracked changes, commit or revert unrelated edits,
  and align child gitlinks through a separate owner decision.
- `existing sync metadata checkpoint`, `existing submodule pin drift`,
  `operation in progress`, `attached Git branches` and `ambiguous repository
  identities` are preflight refusals. Adopt first, finish Git operations,
  reattach branches and fix duplicate IDs, then retry. An unresolvable Git
  identity is not a DevKit refusal; Git fails the commit object creation with
  its own error, no commits are created, and configuring `user.name` and
  `user.email` fixes it.
- `Setup, inventory verification or validation changed tracked files` means
  setup or validation modified tracked inputs before any commit was created.
  Stage or revert those changes and rerun; no commits were created.
- `changed ... while acquiring the operation lock` means metadata, HEADs,
  branches, mappings, pins or staged trees changed between planning and lock
  acquisition. No files were changed; review status and retry.
- A failed commit after a ref update reports `Rollback completed` or `Rollback
  incomplete`. Complete rollback restores refs, saved indexes, tracked content
  and new metadata with expected-old/new checks and removes transient backups.
  Incomplete rollback names each repository's ref, index and content state,
  metadata state and retained index backups under
  `.devkit/backups/sync-commit-<id>/`; inspect `rollback.txt` before retrying.
- A child-only commit may report `pin-drift`: the child branch advanced while
  the root gitlink stayed unchanged. Resolve the pin through a separate
  approved owner decision; commit never moves pins.

## Sync branch fails

`devkit sync -SyncAction branch` requires `-BranchAction create|switch`, `-Name`
and `-Scope`, with no defaults. Review the read-only plan printed without
`-Approve`; missing approval exits `3` with no files changed.

- Missing or invalid `-BranchAction`, `-Name` or `-Scope` exits `1`. Supply
  `create` or `switch`, a valid local branch name and `product`, `devkit` or
  `workspace`. `-From` is accepted only by `create` and must be a full
  40-character local commit id; `-Message`, `-To` and `-PreserveLocal` are
  rejected.
- Names starting with `-` or failing `git check-ref-format --branch` are
  refused. Choose a normal local branch name.
- `existing branch ...` means `create` found the branch already present;
  `local branch ... is missing` means `switch` could not find it in every
  affected repository. DevKit never creates a branch from a remote-tracking ref
  and never deletes branches.
- `dirty`, `operation in progress`, `attached Git branches`, `ambiguous
  repository identities` and `existing submodule pin drift` are preflight
  refusals with exit `4`. Commit or stash tracked changes, finish the Git
  operation, reattach branches, fix duplicate IDs or align pins first.
- `Another sync operation is active or left a lock` or `changed ... while
  acquiring the operation lock` means `.devkit/sync/operation.lock` exists or the
  plan changed before mutation. No files were changed; review status and retry.
- A failed create removes branches it created; a failed switch restores the
  prior symbolic ref and tree in reverse order. Metadata stays unchanged and the
  message reports `Rollback completed` or exact partial state with
  `Rollback incomplete`. Inspect the reported repositories and retry only after
  confirming state.

## Sync merge or cherry-pick fails

`devkit sync -SyncAction merge` and `cherry-pick` apply one approved local
source commit per affected repository. Review the read-only plan printed
without `-Approve`; missing approval exits `3` with no files changed.

- `Pass -Scope ...` or `scope ... requires -ProductCommit/-DevkitCommit` means
  the arguments do not match the action form: product scope takes only
  `-ProductCommit`, devkit scope only `-DevkitCommit`, workspace scope both,
  plus `-ChildCommit <id>=<sha>` for each configured child that the latest
  checkpoint recorded as affected. Multiple children are comma separated.
- `refuses ambiguous repository linkage` or `scope ... must match the affected
  repositories recorded by the latest checkpoint` means the latest checkpoint
  does not link the requested repositories. Commit or record the current state
  first; a `commit` checkpoint contributes `commits`, a merge/cherry-pick
  checkpoint contributes `affected`, and both lists at once are refused.
- `source commit is not available locally`, `is not an ancestor ... and is not
  reachable from a local branch or tag` or `does not resolve to the requested
  commit` mean the supplied commit is missing, dangling or remote-only. Fetch
  it yourself with normal Git first; DevKit never contacts remotes or accepts
  remote-only sources.
- `clean tracked worktrees`, `no merge, rebase, cherry-pick or revert in
  progress`, `attached Git branches`, `found ambiguous repository identities`,
  `existing submodule pin drift` and `requires an existing sync metadata
  checkpoint` are preflight refusals with exit `4`. Commit or stash changes,
  finish the Git operation, reattach branches, fix duplicate IDs, align pins
  and adopt state first.
- `Merge failed in repository '<id>' for source commit` followed by
  `Rollback completed` means a conflict or failure stopped the run; every
  touched repository was restored to the verified pre-operation state, in
  progress markers were aborted and metadata is unchanged. Resolve the conflict
  with normal Git in the source branch first, then retry. DevKit never
  auto-resolves conflicts and never leaves one side committed.
- `Rollback incomplete` names each repository with its ref/index/worktree/
  verification state, the metadata state and the retained backup under
  `.devkit/backups/sync-merge-<id>/` (or `sync-cherry-pick-<id>/`) with
  `rollback.txt`. Inspect that report, repair the named repositories and only
  then remove the retained backup.
- `Another sync operation is active or left a lock` or `changed ... while
  acquiring the operation lock` means `.devkit/sync/operation.lock` exists or
  the workspace or checkpoint changed under the lock. No files were changed;
  review status and retry.

## Sync fetch, pull or push fails

`devkit sync -SyncAction fetch`, `devkit sync -SyncAction pull` and
`devkit sync -SyncAction push` require `-Scope` and an explicitly named
configured remote. Scope `product` or `devkit` takes `-Remote <name>`; scope
`workspace` rejects `-Remote` and requires `-ProductRemote`, `-DevkitRemote`
and one `-ChildRemote <id>=<name>` per affected configured child (comma
separated for several children). `fetch` rejects `-Branch`; `pull` and `push`
require `-Branch` equal to the checked-out branch of every affected
repository. Review the read-only plan printed without `-Approve`; missing
approval exits `3` with no remote or local change.

- `Remote '<name>' is not configured in repository '<id>'`, `has no URL`,
  `contains user information or credentials`, `uses a disallowed transport`
  or `Remote name is not valid` means the remote or its URL cannot be used.
  Add a credential-free remote with normal Git (for example a local bare
  remote or an SSH/HTTPS URL without embedded secrets), name it exactly on the
  command line and retry. DevKit never stores credentials and never echoes the
  raw URL or secret.
- `requires remote branch '<branch>' on remote '<remote>' for repository
  '<id>'` or `requires branch '<branch>' to be checked out in repository
  '<id>'` means the remote branch is missing for `pull` or the wrong local
  branch is checked out. Create/push the branch or switch locally with normal
  Git, then retry. Pushing a new branch is allowed when the remote branch is
  absent.
- `child remotes` parse, duplicate, unknown-id, `requires -ChildRemote for
  configured child`, `must name a configured child repository`, `is not an
  affected repository recorded by the latest checkpoint` and `scope ... must
  match the affected repositories recorded by the latest checkpoint` errors
  mean the workspace remote map or checkpoint linkage does not match the
  requested scope. Commit or merge the affected repositories first, list
  exactly one remote per affected child, product and devkit, and avoid extra
  or duplicate ids.
- `clean tracked worktrees`, `no merge, rebase, cherry-pick or revert in
  progress`, `attached Git branches`, `found ambiguous repository identities`,
  `existing submodule pin drift`, `requires an existing sync metadata
  checkpoint` and `requires workspace state paired; current state is` are
  preflight refusals with exit `4`. Commit or stash changes, finish or abort
  the Git operation, reattach branches, fix duplicate ids, align pins and
  adopt state first.
- `would require force` / `never force-pushes` means a planned remote update
  is not a fast-forward (remote ahead or diverged) or push preflight failed.
  Nothing was pushed. Inspect and reconcile with normal Git; DevKit never
  forces, force-deletes or force-rolls back.
- `Push partial publication. Succeeded: ..., Failed: ..., Not attempted: ...`
  means a remote update failed after earlier pushes succeeded. Remote updates
  cannot be rolled back by DevKit. Inspect every listed remote ref, resolve
  the failure (transport, hook or permission) and publish the remaining refs
  with a new approved push. Restore an unwanted successful remote update only
  with a separate owner-approved operation; never force.
- `changed ... while acquiring the operation lock` or `Another sync operation
  is active or left a lock` means the workspace, checkpoint, branches or
  remotes changed under the lock or `.devkit/sync/operation.lock` exists.
  Inspect state and retry; pull failures roll back local merges through the
  merge recovery rules above.

## Rebase refusals and recovery

```text
Rebase rewrites history and changes existing commit ids. Rerun with -Approve
-ConfirmHistoryRewrite to confirm.
```

Rebase is the only history-rewriting action and demands both `-Approve` and
`-ConfirmHistoryRewrite`. Without either, the plan is printed and nothing
changes. `-RebaseOnto` must be a branch, tag or commit id without leading
dashes; it is resolved separately in each affected repository, and unrelated
histories are refused.

```text
Rebase refuses to run in an unattended context (DEVKIT_UNATTENDED is set).
```

Automation runtimes and scheduled tasks set `DEVKIT_UNATTENDED`; a rebase
requested in such a context is refused before planning. Run rebase only from
an interactive owner decision path.

- `Rebase failed: ... Rollback completed. Restored repositories: ...` means a
  conflict or later failure stopped the rebase and every touched repository
  was restored to its original branch, index and worktree. The checkpoint is
  unchanged. `Backup refs were retained` lists
  `refs/devkit-sync/backup/rebase-<operation>/<repoId>` refs at the original
  heads; resolve the conflict with normal Git and rerun the approved rebase,
  or restore a repository only with a separate owner-approved operation. Never
  force. Remove a retained backup ref only after you no longer need it.
- `Rollback incomplete` with `Retained staging:` means the rollback itself
  failed; the staging directory under `.devkit/sync/` and the backup refs are
  kept for inspection. Do not delete them before understanding the state.
- `Rebase failed in repository ... CONFLICT` followed by hints about
  `git rebase --continue` is Git's own output; DevKit has already aborted and
  rolled back, so do not run those hints. Rerun the approved rebase after
  resolving the conflict.
- Publishing rewritten history is never automatic. Rebase never pushes; use a
  separate approved `push` and expect `would require force` refusals until a
  future owner-approved lease-guarded publish exists.

## Mandatory skill is not ready or has drift

```text
Mandatory skill 'project-docs-manager' is not ready (drift). Run devkit setup.
```

Run `devkit setup` to reinstall it from the pinned Git source. The first install
needs network access to the source recorded in `templates/skills/catalog.json`.
A release-tracked entry (`"release": "latest-stable"`) also checks that source
during later `setup` runs to pick up a newer stable tag; when the source cannot
be reached, the installed content is kept and the check is reported as a
warning. Use `devkit skills status` to see `ok`, `missing`, `drift`, `unlocked`,
`update` or `orphaned` state.

Do not edit `.devkit/skills/<id>/` by hand; it is reproducible and ignored. Keep
local additions under `extensions/` inside the skill, which is preserved across
reinstall, or add a project skill under `.devkit/profile/skills/`.

## Skill lock is untracked

`setup` installs skills after the initial DevKit commit. `skills/lock.json` is
therefore untracked until you or the project DevKit agent commits it. Review and
commit it through the gateway; DevKit never commits it automatically.

## Portable engine refuses another project

A portable engine only serves its owner project or a subdirectory of it. Run it
against its own project, or use the system runtime for other projects. To move a
project to the system runtime, run `init -Force` with `-EngineMode system` or
remove `.devkit/engine` and set `engine.mode` to `system`, then run `setup`.

## `devkit update` cannot find the system runtime

```text
No system DevKit runtime found at 'C:\roms\devkit'.
```

Install the runtime with `roms install devkit`, or set `DEVKIT_RUNTIME_ROOT` to
a runtime directory that contains `runtime.json`, `devkit.ps1` and `VERSION`.
`update` is portable-only; a system project updates with `roms install`.

## `devkit update` refuses an older source

A same-version source is a no-op. An older source is refused unless `-Force` is
passed, because that is a downgrade. Confirm the intended version with the user
before using `-Force`.

If setup fails after the engine swap, `update` restores the previous engine and
config version automatically. Project state (`config.json`, `private/`,
`skills/`, `reports/`, `profile/`) is not overwritten by the swap.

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

Git is required for every project, including plain folders, because `.devkit` is
always its own Git repository. Install Git, reopen the terminal and run
`devkit setup` again.

## Project DevKit repository is missing or invalid

```text
Project DevKit repository is not valid: 'C:\dev\my-project\.devkit'. Run devkit setup or devkit doctor.
```

Run:

```powershell
devkit setup -Path C:\dev\my-project
```

`setup` rebuilds a missing `.devkit/.git`, restores the required `.gitignore`
entries and creates the initial commit when `git.initialCommit` is `true`. It
does not delete real `.devkit` content. If `.devkit` itself is a link, replace
it with a real directory; DevKit refuses to follow a linked repository path.

## DevKit repository has uncommitted changes

This is a warning from `validate` and `doctor`, not a failure. Inspect and commit
the changes through the gateway:

```powershell
devkit git -Path C:\dev\my-project -GitArgumentsJson '["status"]'
devkit git -Path C:\dev\my-project -GitArgumentsJson '["add", "private/report.pdf"]' -Approve
devkit git -Path C:\dev\my-project -GitArgumentsJson '["commit", "-m", "Add report"]' -Approve
```

For a portable project, use
`C:\dev\my-project\.devkit\engine\devkit-git.ps1 --devkit-project C:\dev\my-project`.

## Git gateway says approval is required

Exit code `3` means the command is allowed but needs explicit approval. Review
the exact command and its effect with the user, then rerun it with `-Approve`
(`devkit git`) or `--devkit-approve` (`devkit-git.ps1`).

In `manual` mode, every write prints the command instead of running it, even
with approval. Change `git.mode` only with the user's agreement.

## Git gateway denied the command

Exit code `4` means the gateway will not run the command. Outside the gateway,
the same code covers private-data rules, tracked-path guards and `-Force`
replacement refusals. Do not bypass a refusal with
raw `git`, `-C`, `--git-dir` or a changed environment. Common gateway reasons:

- `-C` or a global Git option points outside `.devkit`.
- `config --global`, `--system` or `--file` is used.
- A submodule, alias, credential URL, `ext::` or `fd::` transport is used.
- A force, editor, interactive or hook-bypass option is used.
- The command is not supported by the policy.

If the operation is legitimate, create a sanitized capability report and send it
to the `devkit-core` maintainer after the user agrees.

## A command refused a safety or policy rule

Exit code `4` outside the Git gateway means DevKit refused to overwrite,
delete or collect something it does not own. The message names the rule. Fix
the state instead of forcing the command: untrack the path, commit the
collected copy, or remove the conflicting link. `-Force` only bypasses the
limits the message names.

## Exit code 5

Code `5` means a runtime dependency is missing. Commands that require Git exit
`5` when Git is not on `PATH`. Install the dependency and rerun the command.
Usage, config and environment errors exit `1`, and their message names the
fix.

## Reports do not contain enough detail

That is intentional. Reports are sanitized before they are written: only engine
metadata, command and reason tokens, exit codes and numeric counts are kept.
Use the local audit log `.devkit/reports/git.log` for the local decision history.
Do not paste paths, repository names, URLs, secrets or file contents into a
report.

## Report was prepared instead of posted

A remote send posts only when all of these are true:

- `-Approve` was passed.
- `maintainer.reportTarget` is empty.
- `maintainer.reportRemote` matches the installed runtime's `runtime.json`
  `reportRemote`.
- The runtime has a valid `reportRepo`.
- `gh` is installed and authenticated.
- The report passes sanitization.

Otherwise DevKit writes `<report>.issue.md` next to the local report and prints
the issue URL for manual submission. This is success, not failure. Install and
authenticate `gh`, or restore the packaged default target, to post directly.

## Report target is missing

When no local report target is configured, a local send falls back to
`<maintainer.coreRepository>/reports/inbox`. When `maintainer.coreRepository` is
also empty, the send fails and asks the user for the `devkit-core` checkout
path. A remote send requires `maintainer.reportRemote` or an `http(s)`
`maintainer.reportTarget`. Save the choice in `.devkit/config.json`, run
`devkit setup` and commit the config through the gateway. The report is still
created locally first.

## Private docs source is missing

When `privateData.docs.required` is `false`, setup and validation warn and
continue. When it is `true`, they fail. Create the source directory or set
`required` to `false`.

## Private dataset source is missing

Datasets default to `required: true`. Set `required` to `false` for a dataset
that is not always mounted, or fix the source path.

## `private collect` refuses a file

`collect` refuses tracked files, files with uncommitted changes, links, `.git`
metadata, paths under `.devkit`, sensitive names such as `.env` or `*.pem`, and
data above the caps. Commit or untrack the file first if that is intended.
Never bypass a secret refusal with `-Force`; move secrets to environment
variables instead.

## `private collect` is too large

The default caps are 100 MiB per file and 500 MiB per operation. Prefer a
`datasets` mount for large data. `-Force` bypasses the caps and is allowed only
with explicit user approval.

## `private prune` refuses the source

`prune` removes the original link or file only after the collected copy is
committed, clean and hash-matching, and the source is untracked and unchanged.
Run `devkit private verify`, commit the collected copy, or use `restore` when the
source is needed again. A private copy is never deleted by these commands.

## `validate` says a managed path is tracked

A path that DevKit manages is already tracked by Git. Remove it from the index
only after confirming the file is not real project content:

```powershell
git -C C:\dev\my-project rm --cached AGENTS.md
```

Never remove a tracked source file just to make validation pass.

## `validate` says the DevKit repository tracks an ignored path

```text
Project DevKit repository tracks an ignored path: 'generated/AGENTS.md'.
```

An ignored path was committed earlier. Remove it from the DevKit index only
after confirming it is generated or machine-local:

```powershell
devkit git -Path C:\dev\my-project -GitArgumentsJson '["rm", "--cached", "generated/AGENTS.md"]' -Approve
```

Then run `devkit setup` and `devkit validate` again. Never remove
`.devkit/config.json`, `.devkit/profile/**`, `.devkit/private/**`,
`.devkit/skills/lock.json` or a report just to make validation pass.

## Broken links after moving the project

Absolute link targets break when the project or engine moves. Rerun:

```powershell
devkit setup -Path C:\dev\my-project -Force
```

DevKit backs up the broken link before replacing it. A portable engine that moved
with the project can run its own `setup`; a system project uses `devkit`.

## Restore a backup

Backups are directories under `.devkit/backups` in the project. Each contains
the replaced file or directory, or a `links.txt` describing the replaced link.
Copy the backup back to its original path, then rerun `setup`.

## Doctor fails on directory links

Directory links are required for `.opencode/` and `.openclaude/`. A junction
normally works without administrator rights. If both a symbolic link and a
junction fail, the filesystem does not support reparse points, or a security
policy blocks them. Move the project to a local NTFS volume and retry.

## Doctor warns about the maintainer path

A missing maintainer path and missing file symlinks are warnings. A default
remote report without `gh` becomes prepare-only, and a local report send has no
inbox. Install and authenticate `gh`, or set `maintainer.coreRepository`, and
run `setup`.

## Doctor warns about a private context file

`doctor` warns when `CONTEXT.md` sits directly under `.devkit/private/` and
`instructions.context` in `.devkit/config.json` does not reference it. The file
is usually data migrated from an older governance folder; the engine never
writes a context file at that path and never moves private data itself. Either
move the file to `.devkit/private/context/CONTEXT.md`, point
`instructions.context` at it and run `devkit setup`, or delete or archive the
file when it is stale. With private docs enabled, `init` writes the context to
`.devkit/private/context/CONTEXT.md` by default; see `docs/PRIVATE-DATA.md`.
