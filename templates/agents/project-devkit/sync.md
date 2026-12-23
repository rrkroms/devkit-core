# DevKit workspace synchronization

Load for sync `status`, `adopt`, `reset`, `uncommit`, `commit` and `branch`.
Merge, rebase, remote and submodule work need owner decisions.
`project-devkit` is private-only: coordinated commits and product branch
actions are product-owner workflows.

## Read-only status

`devkit sync -SyncAction status -Path <project>` reports the checkpoint (`none`
if absent), branches, HEADs, staged/unstaged state, operation markers, pins,
inventory digest, live differences and one state: `paired`, `unpaired`,
`external-change`, `dirty`, `operation-in-progress`, `ambiguous` or
`pin-drift`. Status writes nothing; review live differences even if paired.
Duplicate IDs and unresolved HEADs are errors.

## Adopt current state

`devkit sync -SyncAction adopt -Approve` appends a schema 1 checkpoint to
`refs/devkit-sync/state` without commits or branch or pin moves. It refuses
tracked changes, in-progress operations, ambiguous identities and pin drift;
paired state is a no-op.

## Scoped reset and uncommit

Run only after explicit user choice of scope and target; never infer `-Scope`
or `-To`:

```
devkit sync -SyncAction reset -Scope product -To <commit> -Approve -PreserveLocal
devkit sync -SyncAction uncommit -Scope devkit -To <commit> -Approve -PreserveLocal
```

Targets are full local ancestor commits; workspace targets are schema 1
checkpoints under `refs/devkit-sync/state` with matching mappings, branches,
commits and pins. Product-only reset refuses to strand a pin. Missing approval
prints the plan and exits `3`. Preflight refuses dirty worktrees, in-progress
operations, ambiguous IDs, pin drift or no checkpoint; a lock revalidates
HEADs, mappings and metadata. Reset snapshots local state without following
datasets, hard-resets scoped repositories, restores local content, runs setup
without tool migration, inventory verify and validation, and reports `paired`.
Uncommit soft-resets, leaves changes staged, skips setup and validation,
reports dirty.

Failure restores changed repositories and local content, leaves metadata
unchanged, retains `.devkit/backups/sync-<id>/` and reports partial state.
Never remove `.devkit/sync/operation.lock` while sync runs.

## Product-owner coordinated commit

`devkit sync -SyncAction commit -Message <message> -Approve` commits only
staged tracked changes with one shared message, moves no pin, runs no hooks and
never contacts remotes. Missing `-Approve` prints the plan and exits `3`. It
refuses missing checkpoints, unstaged affected changes, staged gitlinks, empty
trees, pin drift, in-progress operations, detached branches and duplicate IDs
(exit `4`). Failure rolls back or reports retained backups under
`.devkit/backups/sync-commit-<id>/`.

## Local branches

Use `devkit sync -SyncAction branch -BranchAction create|switch -Name <branch>
-Scope product|devkit|workspace [-From <commit>] -Approve` only after explicit
user choice. `create` uses a full local commit id or HEAD, writes no metadata,
branch, index or worktree change. `switch` requires local branches and
appends `operation=branch`, scope and target metadata. Both need `-Approve`
(missing exits `3`), refuse dirty, in-progress, detached, duplicate,
pin-drift, wrong branch or invalid names (exit `4`), run no hooks, delete no
branch and never contact remotes.

## Direct Git and recovery

A direct commit, reset, switch, merge or cherry-pick makes state
`external-change`. Adopt only intentional state; recover mistakes with
approval.
