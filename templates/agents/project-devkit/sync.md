# DevKit workspace synchronization

Mutations plan first: no `-Approve` exits `3`, refusals `4`.
Remote, pin and history-rewrite choices stay with owners; commits, merges
and branches are product-owner workflows. `project-devkit` is private-only.

## Status and adoption

`devkit sync -SyncAction status` reports checkpoint,
inventory, pins and state (`paired`, `unpaired`, `external-change`, `dirty`,
`operation-in-progress`, `ambiguous`, `pin-drift`).

`devkit sync -SyncAction adopt -Approve` appends schema 1 metadata to
`refs/devkit-sync/state` without moving branches or pins; refuses tracked
changes, in-progress ops, ambiguous IDs, pin drift.

## Scoped reset and uncommit

`devkit sync -SyncAction reset -Scope <scope> -To <commit> -PreserveLocal
-Approve` and `devkit sync -SyncAction uncommit -Scope <scope> -To <commit>
-PreserveLocal -Approve`. Targets: local ancestors; workspace checkpoints;
product-only reset refuses to strand a pin. Reset snapshots local state,
hard-resets scoped repos, restores local content, runs setup, reports
`paired`; uncommit soft-resets and reports dirty. Failure restores repos and
local content, keeps metadata unchanged, retains
`.devkit/backups/sync-<id>/`. Never delete `.devkit/sync/operation.lock`.

## Product-owner coordinated commit

`devkit sync -SyncAction commit -Message <message> -Approve` commits only
staged tracked changes; no pin moves, hooks or remotes. Refuses unstaged
changes, staged gitlinks, pin drift, in-progress operations, detached
branches or missing checkpoint; failure rolls back.

## Coordinated merge and cherry-pick

`devkit sync -SyncAction merge|cherry-pick -Scope product|devkit|workspace
-ProductCommit <sha> -DevkitCommit <sha> [-ChildCommit <id>=<sha>] -Approve`.
Scope must match latest checkpoint linkage (commit `commits`;
merge/cherry-pick/rebase `affected`). Apply children, product, private;
conflict stops and restores refs, indexes, worktrees; never auto-resolve,
rewrite history, contact remotes, move pins or run hooks. Appends merge
metadata.

## Local branches

`devkit sync -SyncAction branch -BranchAction create|switch -Name <branch>
-Scope product|devkit|workspace [-From <commit>] -Approve`. `create` uses a
local commit or HEAD, writes no metadata; `switch` requires local branches,
appends `operation=branch` metadata. Unsafe preflight refuses.

## Fetch, pull and push

`devkit sync -SyncAction fetch|pull|push -Scope product|devkit|workspace
-Remote <remote> [-Branch <branch>] -Approve` (`workspace`: `-ProductRemote`,
`-DevkitRemote`, `-ChildRemote <id>=<remote>`). Fetch takes no `-Branch`,
updates remote-tracking refs only, reports drift, never merges. Pull is
fetch plus
approved mapped merge; pull/push require matching `-Branch`. Push publishes
children, product, private branch, then metadata without force; partial
failure names succeeded, failed and unattempted refs; remote updates cannot
be rolled back.

## Rebase

`devkit sync -SyncAction rebase -Scope <scope> -RebaseOnto <branch-or-commit>
-ConfirmHistoryRewrite -Approve`: replays affected branches onto the
per-repository target; unrelated histories refuse. Plan shows replay range
and count; lock-time mismatch aborts. Backup refs
`refs/devkit-sync/backup/rebase-<op>/<repoId>` pin heads. Any
failure rolls touched repos back, checkpoint unchanged, backup refs
retained; removed only after the `operation=rebase` checkpoint is paired.
Refuses `DEVKIT_UNATTENDED` before planning. Never publishes, forces
or auto-resolves.
