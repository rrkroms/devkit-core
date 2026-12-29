# Errors and recovery

> Type: Reference | Status: Implemented | Verified against: 85e04d8

## Purpose and scope

This file owns the error categories, exit-code contract and recovery
guarantees of the engine. Step-by-step fixes live in
`docs/TROUBLESHOOTING.md`; the command surface lives in `docs/API_SPEC.md`.

## Definitions used in this file

- **Fail-closed** — an operation stops before completing and leaves recorded
  state untouched unless its rollback explicitly restores it.
- **Exit code** — the process exit code carried in exception data
  (evidence: `src/Lib/Errors.ps1`).

## Specification

### Error categories and codes

| Code | Category | Meaning | Evidence |
|---|---|---|---|
| `0` | success | Command completed | suite exit conventions |
| `1` | usage error | Invalid arguments or refused context (e.g. runtime command from a core checkout) | `docs/ARCHITECTURE.md` Roles |
| `2` | validation violation | A read-only check found drift or invalid state | `docs/INVENTORY.md` verify |
| `3` | failed requirement | A precondition or invariant was not met | `src/Lib/Errors.ps1:10` |
| `4` | registration error | `inventory register` refused the path (e.g. non-existent link) | `src/Lib/Inventory.ps1:795` |

The authoritative, complete exit-code table is the one in `docs/COMMANDS.md`
and `docs/ARCHITECTURE.md`; unlisted codes resolve there.

### Recovery guarantees

| Operation | Failure behaviour | Recovery |
|---|---|---|
| `devkit private collect` / prune / restore | Staged before committed; recorded targets preserved | Rollback restores the previous placement; backups under `.devkit/backups/` (evidence: `docs/PRIVATE-DATA.md`) |
| `devkit update` (portable) | Stages the new engine in `.devkit/engine.new`; setup failure restores the previous engine and config version | Previous engine stays active; staging removed (evidence: `CHANGELOG.md`) |
| `devkit sync` merge / cherry-pick | Fail-closed on conflict | Affected source commits re-applied only with local preservation; conflict recovery documented in `docs/COMMANDS.md` (evidence: `CHANGELOG.md`) |
| `devkit sync` reset / uncommit | Refuses without explicit scope | Recorded targets restored with local preservation and rollback (evidence: `README.md` Safety) |
| `devkit sync` rebase | Only with `-ConfirmHistoryRewrite` | Backup refs taken first; rollbacks restore branch refs; never publishes or force-pushes (evidence: `README.md` Safety) |
| `-Force` path replacement | Backs up existing paths first | Backups under `.devkit/backups/` before replacement (evidence: `README.md` Safety) |
| Remote actions | Never roll back successful remote updates; partial publication is reported | User inspects the printed per-remote results (evidence: `README.md` Safety) |

### Retry semantics

Read-only commands (`status`, `verify`, `doctor`, `validate`) are safe to
re-run at any time. Mutating commands are not retried blindly: resolve the
reported cause first, then re-run the specific action (evidence:
`docs/TROUBLESHOOTING.md` recovery flows).

## Algorithms

None. Per-command behaviour is owned by `docs/COMMANDS.md`.

## Examples

`inventory verify` exits `2` and names the violation class (for example
`hash-drift` on one path); the fix is to resolve the cause and run
`inventory scan` before `verify` again (evidence: `docs/INVENTORY.md` Status
results).

## Forbidden

- Silent rollback of successful remote updates.
- Automatic retries of mutating commands.
- Removing or rewriting the exit-code contract without the `Workspace` suite
  (evidence: `tests/README.md`).

## Extension points

None. New failure modes take a row in the tables above plus a suite check.

## Open items

None pending.
