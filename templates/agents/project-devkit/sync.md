# DevKit workspace synchronization

Load for sync `status`, `adopt`, `reset` and `uncommit`. Do not use for merge,
cherry-pick, rebase, remote or submodule alignment; those need separate owner
decisions.

## Read-only status

Run `devkit sync -SyncAction status -Path <project>` to inspect the latest
checkpoint (`none` if absent), product, child and `.devkit` branches, HEADs and
paths, staged/unstaged state, real Git-dir operation markers, root gitlink
pins, the recorded inventory digest and live inventory differences. State is
`paired`, `unpaired`, `external-change`, `dirty`, `operation-in-progress`,
`ambiguous` or `pin-drift`, with a recovery hint.

Status never changes files, indexes or refs; raw Git changes appear at the next
status call. Review live inventory differences even when `paired`. Duplicate
config IDs and unresolved or unborn Git HEADs are errors, not states to adopt.

## Adopt current state

`devkit sync -SyncAction adopt -Approve` appends a schema 1 checkpoint at
`refs/devkit-sync/state:checkpoint.json` without creating working-branch
commits, moving branches or pins, or rewriting history. Ignored `.devkit/sync/`
staging and compare-and-swap updates protect parentage and user files.

Review status first. Adoption refuses tracked changes, operations in progress,
ambiguous identities and pin drift. Paired state is a no-op; verify `paired`.

## Scoped reset and uncommit

Run only after an explicit user decision naming scope and target:

```powershell
devkit sync -SyncAction reset -Scope product -To <commit> -Approve -PreserveLocal
devkit sync -SyncAction uncommit -Scope devkit -To <commit> -Approve -PreserveLocal
devkit sync -SyncAction reset -Scope workspace -To <checkpoint> -Approve -PreserveLocal
```

Never infer or default `-Scope` or `-To`. Product and private targets are full
40-character local ancestor commits; a workspace target is a schema 1
checkpoint commit reachable from `refs/devkit-sync/state`, with matching
branches, repository mappings, child commits and root gitlinks. Product-only
reset refuses to strand a submodule pin. Sync never contacts remotes.

Both actions require clean worktrees, no operation in progress, unambiguous IDs,
no existing pin drift, an existing checkpoint, `-Approve` and `-PreserveLocal`.
Missing approval prints the read-only plan and exits `3`. A lock revalidates
HEADs, mappings and metadata before mutation. Local overlays, config, audit log
and mount link definitions are snapshotted without following datasets. Reset
hard-resets scoped repositories, restores local content, runs setup without
real-folder migration, inventory verify and validation, and reports `paired`.
Uncommit soft-resets scoped repositories, leaves changes staged, skips setup
and validation, and reports `dirty`; review before committing or stashing.

On failure after mutation, only changed or touched repositories and local
content roll back, metadata is not advanced and `.devkit/backups/sync-<id>/`
retains the backup; review rollback errors before retrying. Do not remove
`.devkit/sync/operation.lock` unless no sync operation is running.

## Direct Git and recovery

A direct commit, reset, branch switch, merge or cherry-pick makes state
`external-change`. Review status and adopt only intentional state; for mistakes
use the owner-approved recovery workflow. Pre-adoption history stays unpaired.
`project-devkit` remains private-only; coordinated product or child operations
need the appropriate owner and approval.
