# DevKit workspace synchronization

Sync mutations plan first: missing `-Approve` exits `3`, refusals `4`.
Rebase, remote and pin choices stay with owners. `project-devkit` is
private-only; commits, merges and branches are product-owner workflows.
Direct Git changes make `external-change`; adopt only intentional state.

## Status and adoption

`devkit sync -SyncAction status -Path <project>` reports checkpoint,
inventory, pins and state (`paired`, `unpaired`, `external-change`, `dirty`,
`operation-in-progress`, `ambiguous`, `pin-drift`). Duplicate IDs or
unresolved HEADs error.

`devkit sync -SyncAction adopt -Approve` appends schema 1 metadata to
`refs/devkit-sync/state` without moving branches or pins; refuses tracked
changes, in-progress operations, ambiguous IDs, pin drift. Paired is a no-op.

## Scoped reset and uncommit

`devkit sync -SyncAction reset -Scope <scope> -To <commit> -PreserveLocal`
and `devkit sync -SyncAction uncommit -Scope <scope>` (same `-To`,
`-PreserveLocal`) require `-Approve`. Targets: local ancestors; workspace:
schema 1 checkpoints. Product-only reset refuses to strand a pin. Lock
revalidates. Reset snapshots local state, hard-resets scoped repos, restores
local content, runs setup, reports `paired`. Uncommit soft-resets, leaves
staged changes, reports dirty. Failure restores repos and local content,
leaves metadata unchanged, retains `.devkit/backups/sync-<id>/`. Never delete
`.devkit/sync/operation.lock` during sync.

## Product-owner coordinated commit

`devkit sync -SyncAction commit -Message <message> -Approve` commits only
staged tracked changes; no pin moves, hooks or remotes. Refuses unstaged
changes, staged gitlinks, pin drift, in-progress operations, detached
branches, duplicate IDs or missing checkpoint; failure rolls back or reports
`.devkit/backups/sync-commit-<id>/`.

## Coordinated merge and cherry-pick

`devkit sync -SyncAction merge|cherry-pick -Scope product|devkit|workspace
-ProductCommit <sha> -DevkitCommit <sha> [-ChildCommit <id>=<sha>] -Approve`.
Scope must match latest checkpoint linkage (commit `commits`; merge
`affected`) or exits `4`. Sources: full local SHAs, ancestors or branch/tag
reachable. Apply children, product, private; conflict stops and restores
refs, indexes, worktrees; never auto-resolve, rewrite history, contact
remotes, move pins or run hooks. Success appends `operation=merge` or
`operation=cherry-pick` metadata. Incomplete recovery retains
`.devkit/backups/sync-merge-<id>/`.

## Local branches

`devkit sync -SyncAction branch -BranchAction create|switch -Name <branch>
-Scope product|devkit|workspace [-From <commit>] -Approve`. `create` uses a
local commit or HEAD, writes no metadata; `switch` requires local branches,
appends `operation=branch` metadata. Unsafe preflight refuses; no hooks,
deletions or remotes.

## Fetch, pull and push

No inferred remote, branch or credential.
`devkit sync -SyncAction fetch|pull|push -Scope product|devkit|workspace
-Remote <remote> [-Branch <branch>] -Approve` (`workspace`: `-ProductRemote`,
`-DevkitRemote`, `-ChildRemote <id>=<remote>`). Fetch takes no `-Branch`,
updates remote-tracking refs only, reports drift, never merges. Pull is fetch
plus approved mapped merge; pull/push require matching `-Branch`. Push
publishes children, product, private branch, then `refs/devkit-sync/state`
without force; partial failure names succeeded, failed and unattempted refs;
remote updates cannot be rolled back.
