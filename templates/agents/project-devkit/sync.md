# DevKit workspace synchronization

Load for sync actions. Mutating actions plan first; missing `-Approve`
exits `3`, refusals exit `4`. Rebase, remote and pin work need owner
decisions. `project-devkit` is private-only: commits, merges and branch
actions are product-owner workflows. Direct Git changes make state
`external-change`; adopt only intentional state.

## Read-only status

`devkit sync -SyncAction status -Path <project>` reports checkpoint,
branches, HEADs, staged/unstaged state, markers, pins, inventory digest, live
differences and one state (`paired`, `unpaired`, `external-change`, `dirty`,
`operation-in-progress`, `ambiguous`, `pin-drift`). Duplicate
IDs and unresolved HEADs error.

## Adopt current state

`devkit sync -SyncAction adopt -Approve` appends a schema 1 checkpoint to
`refs/devkit-sync/state` without commit, branch or pin moves; refuses tracked
changes, in-progress operations, ambiguous identities, pin drift. Paired is a
no-op.

## Scoped reset and uncommit

Only on explicit choice; never infer `-Scope`/`-To`. Require `-Scope`, `-To`,
`-PreserveLocal`, `-Approve`:
`devkit sync -SyncAction reset -Scope <scope> -To <commit> -PreserveLocal`;
`devkit sync -SyncAction uncommit -Scope <scope> -To <commit> -PreserveLocal`.
Targets: full local ancestor commits; workspace: schema 1 checkpoints under
`refs/devkit-sync/state` matching mappings, branches, pins.
Product-only reset refuses to strand a pin. A lock revalidates HEADs,
mappings, metadata. Reset snapshots local state, hard-resets scoped
repositories, restores local content, runs setup, reports `paired`. Uncommit
soft-resets, leaves staged changes, reports dirty. Failure restores
repositories and local content, leaves metadata unchanged, retains
`.devkit/backups/sync-<id>/`. Never remove `.devkit/sync/operation.lock`
while sync runs.

## Product-owner coordinated commit

`devkit sync -SyncAction commit -Message <message> -Approve` commits only
staged tracked changes with one shared message; no pin moves, hooks or
remotes. Refuses missing checkpoints, unstaged changes, staged gitlinks, pin
drift, in-progress operations, detached branches, duplicate IDs; failure
rolls back or reports `.devkit/backups/sync-commit-<id>/`.

## Coordinated merge and cherry-pick

`devkit sync -SyncAction merge|cherry-pick -Scope product|devkit|workspace
-ProductCommit <sha> -DevkitCommit <sha> [-ChildCommit <id>=<sha>] -Approve`
(single-repo takes only its commit). Scope must match latest checkpoint
linkage (`commits` after commit, `affected` after merge/cherry-pick); missing
or ambiguous linkage exits `4`. Sources: full 40-character local ids,
ancestors or reachable from a local branch or tag. Apply configured children,
product, private; any conflict stops and restores refs, indexes, worktrees;
never auto-resolve, leave one committed side, rewrite history, contact
remotes, move pins or run hooks. Success appends `operation=merge`
or `operation=cherry-pick` metadata, reports `paired`/`pin-drift`. Incomplete
recovery names states, retains `.devkit/backups/sync-merge-<id>/`.

## Local branches

Only on explicit choice.
`devkit sync -SyncAction branch -BranchAction create|switch -Name <branch>
-Scope product|devkit|workspace [-From <commit>] -Approve`. `create` uses a
full local commit id or HEAD, writes no metadata; `switch` requires local
branches, appends `operation=branch` metadata. Both refuse unsafe preflight,
run no hooks, delete no branch, never contact remotes.
