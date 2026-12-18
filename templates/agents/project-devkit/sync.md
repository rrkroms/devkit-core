# DevKit workspace synchronization

Load this file for `devkit sync -SyncAction status` and current-state
`devkit sync -SyncAction adopt`. Do not use it for reset, merge, cherry-pick,
rebase or submodule alignment; those are separate later phases.

## Read-only status

Run `devkit sync -SyncAction status -Path <project>` to inspect:

- Latest checkpoint commit, or `none`.
- Product root, configured child repositories and `.devkit` branches, HEADs and
  relative paths.
- Separate staged/unstaged tracked state and merge/rebase/cherry-pick/revert
  state, including real Git directories for submodules and linked worktrees.
- Root gitlink expectations versus actual child HEADs.
- Recorded inventory digest and live inventory differences without scanning or
  rewriting the manifest.
- State: `paired`, `unpaired`, `external-change`, `dirty`,
  `operation-in-progress`, `ambiguous` or `pin-drift`, plus a recovery hint.

Status never changes files, indexes or Git refs. Raw Git operations are detected
at the next status call, not mirrored in the background. A `paired` checkpoint
does not hide live inventory differences; review those through the separate
inventory workflow. Duplicate config IDs and unresolved/unborn Git HEADs are
clear errors, not states to adopt.

## Adopt the current state

`devkit sync -SyncAction adopt -Approve` records the current compatible workspace
state as an append-only checkpoint in `refs/devkit-sync/state`. It does not
create product or private working-branch commits, move branches, rewrite history
or alter agent definitions. Metadata is stored in Git objects through unique
ignored `.devkit/sync/` staging and an alternate index, not in a working branch.
Compare-and-swap ref updates preserve checkpoint parentage and refuse concurrent
replacement. A user-owned `.devkit/checkpoint.json` is never used as staging.

Before approval, inspect status. Adoption refuses:

- Staged or unstaged tracked changes; ignored local files are allowed and are
  represented only through inventory metadata.
- Merge, rebase, cherry-pick or revert in progress.
- Ambiguous repository identities.
- Submodule pin drift. Align children through an explicit owner decision; DevKit
  never moves them automatically.

If the current state already matches the checkpoint, adoption is a no-op. After
writing, the runtime reads and verifies the checkpoint and reports `paired`.

## Direct Git and recovery

A direct product/private commit, reset, branch switch, merge or cherry-pick can
make the state `external-change`. Run `status` first. If the new state is
intentional, review it and adopt the current HEADs. If it was a mistake, use the
owner-approved recovery workflow; never let the runtime silently undo it or
fabricate older mappings. Pre-adoption history remains unpaired.

`project-devkit` remains private-only. Coordinated product operations require the
appropriate product owner/agent and approval. Never use autonomous mode to
bypass dirty-tree, destructive, remote, credential or submodule safeguards.
