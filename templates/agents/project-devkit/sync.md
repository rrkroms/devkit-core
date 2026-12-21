# DevKit workspace synchronization

Load for sync `status`, `adopt`, `reset`, `uncommit` and `commit`. Merge,
cherry-pick, rebase, remote and submodule work need owner decisions.
Coordinated commits are a product-owner workflow; `project-devkit` is
private-only and never runs `commit`.

## Read-only status

Run `devkit sync -SyncAction status -Path <project>` to inspect the checkpoint
(`none` if absent), branches, HEADs, staged/unstaged state, operation
markers, root gitlink pins, inventory digest and live differences.
State is `paired`, `unpaired`, `external-change`, `dirty`,
`operation-in-progress`, `ambiguous` or `pin-drift`.

Status writes nothing. Review live inventory differences
even when `paired`. Duplicate config IDs and unresolved or unborn Git HEADs are
errors, not adoptable states.

## Adopt current state

`devkit sync -SyncAction adopt -Approve` appends a schema 1 checkpoint at
`refs/devkit-sync/state:checkpoint.json` without branch commits, moving
branches or pins, or rewriting history. Ignored staging and
compare-and-swap protect parentage. Review status first; adoption refuses
tracked changes, in-progress operations, ambiguous identities and pin drift.
Paired state is a no-op.

## Scoped reset and uncommit

Run only after an explicit user decision naming scope and target:

```powershell
devkit sync -SyncAction reset -Scope product -To <commit> -Approve -PreserveLocal
devkit sync -SyncAction uncommit -Scope devkit -To <commit> -Approve -PreserveLocal
devkit sync -SyncAction reset -Scope workspace -To <checkpoint> -Approve -PreserveLocal
```

Never infer or default `-Scope` or `-To`. Targets are full local
ancestor commit ids; workspace targets are schema 1 checkpoints reachable from
`refs/devkit-sync/state` with matching branches, mappings, child commits and
root gitlinks. Product-only reset refuses to strand a pin. Sync never contacts
remotes.

Both require clean worktrees, no operation in progress, unambiguous IDs, no
existing pin drift, an existing checkpoint, `-Approve` and `-PreserveLocal`.
Missing approval prints the plan and exits `3`. A lock revalidates HEADs,
mappings and metadata. Reset snapshots local state without following datasets,
hard-resets scoped repositories, restores local content, runs setup without
real-folder migration, inventory verify and validation, and reports `paired`.
Uncommit soft-resets, leaves changes staged, skips setup and validation, and
reports `dirty`.

On failure after mutation, only changed or touched repositories and local
content roll back; metadata is not advanced and `.devkit/backups/sync-<id>/`
retains the backup. Do not remove `.devkit/sync/operation.lock` while sync
may be running.

## Product-owner coordinated commit

`devkit sync -SyncAction commit -Message <message> -Approve` is a product-owner
workflow, not for `project-devkit`. It commits only staged tracked changes with
one shared message, moves no pin, runs no hooks and never contacts remotes.
Without `-Approve` it prints the read-only plan and exits `3`. It refuses
missing checkpoints, unstaged affected changes, staged gitlinks, empty trees,
pin drift, in-progress operations, detached/unresolved branches and
duplicate IDs with exit `4`. Failure rolls back or reports retained backups under
`.devkit/backups/sync-commit-<id>/`.

## Direct Git and recovery

A direct commit, reset, branch switch, merge or cherry-pick makes state
`external-change`. Adopt only intentional state; use owner-approved
recovery for mistakes.
