# Command reference

> Type: Reference | Status: Implemented | Verified against: 85e04d8

## Purpose and scope

This file owns the public command surface of the `devkit` CLI: the commands,
their action parameters and their exit-code contract. Full option tables and
prose behaviour are owned by `docs/COMMANDS.md`, which remains the detailed
reference; this file is the single summary of what is public.

## Definitions used in this file

- **Action** — the first-level switch that selects what a command does, e.g.
  `-InventoryAction scan`.
- **Exit code** — the process exit code carried in the exception data of a
  failed requirement (evidence: `src/Lib/Errors.ps1`).

## Specification

### Commands

| Command | Action / key options | Effect |
|---|---|---|
| `devkit init` | `-Path`, `-WorkspaceKind`, optional `-EngineMode portable` | Creates the schema 2 config, project profile and initial private commit (evidence: `README.md` Quick start) |
| `devkit setup` | `-Path`, `-NoToolMigration` | Generates links, agents, task context and tool config; refreshes the inventory (evidence: `docs/COMMANDS.md`) |
| `devkit validate` | `-Path` | Validates config, links, excludes, inventory-entry structure and the private repository (evidence: `docs/COMMANDS.md`) |
| `devkit doctor` | `-Path` | Diagnoses workspace state and roles (evidence: `src/Commands/Get-DevKitDoctor.ps1`) |
| `devkit inventory` | `-InventoryAction scan/list/status/verify/register`, `-InventoryPath` | Rebuilds, lists, diffs, validates or classifies the unified inventory (evidence: `docs/INVENTORY.md`) |
| `devkit private` | collect / prune / restore lifecycle actions | Moves sources into `.devkit/private` with live links, hashing and rollback (evidence: `docs/PRIVATE-DATA.md`) |
| `devkit git` | scoped gateway actions | The only path for `.devkit` Git operations, with `manual`/`ask`/`auto` policy modes (evidence: `docs/ARCHITECTURE.md`) |
| `devkit sync` | `-SyncAction status/commit/branch/merge/cherry-pick/fetch/pull/push/rebase`, `-ProductRemote`, `-DevkitRemote`, `-ChildRemote`, `-ChildCommit <id>=<sha>`, `-ConfirmHistoryRewrite` | Read-only status by default; approval-gated workspace operations; only confirmed rebase rewrites history (evidence: `docs/COMMANDS.md`) |
| `devkit skills` | catalog actions | Installs catalogued skills at pinned commit SHAs or resolved stable release tags into `.devkit/skills` (evidence: `templates/skills/catalog.json`, `docs/COMMANDS.md`) |
| `devkit update` | portable projects | Stages, activates and validates a new engine, restoring the previous one on failure (evidence: `CHANGELOG.md`) |
| `devkit report` | local preparation; `-SendTarget`, `-Approve` | Writes a sanitized `.issue.md`; posts to the default GitHub target only with `-Approve` and available `gh` (evidence: `docs/COMMANDS.md`) |
| `devkit version` | — | Prints the engine version (evidence: `README.md`) |

### Exit codes

| Code | Meaning | Evidence |
|---|---|---|
| `0` | Success | suite exit conventions |
| `2` | Validation violation (e.g. `inventory verify` on a failed check) | `docs/INVENTORY.md`; `Workspace` suite exit-code checks |
| `3` | Failed requirement | `src/Lib/Errors.ps1:10` |
| `4` | Registration error (e.g. `external-link` without an existing link) | `src/Lib/Inventory.ps1:795` |

The complete exit-code table is owned by `docs/COMMANDS.md`; codes not listed
here resolve there.

### Continuity contract

Read-only actions (`inventory list`, `inventory status`, `doctor`,
`version`) never mutate state. Mutating actions stage or write only after
their approval gates; no action removes unrelated branches, aligns submodule
pins implicitly or publishes history without explicit confirmation (evidence:
`README.md` Safety section).

## Algorithms

None. Behaviour per command is owned by `docs/COMMANDS.md`.

## Examples

```powershell
devkit inventory -Path C:\dev\my-project -InventoryAction verify
```

Exits `0` when the manifest matches the live workspace and `2` on the first
violation class reported by `status` (evidence: `docs/INVENTORY.md`).

## Forbidden

- A public command or action missing from the table above; new commands are
  added here and in `docs/COMMANDS.md` together (the `Core` suite checks help
  vocabulary; evidence: `tests/cases/09-static.ps1`).
- Bypassing the scoped gateway for `.devkit` Git work.

## Extension points

New commands register in the CLI loader and help, then take a row here and a
section in `docs/COMMANDS.md` (evidence: `docs/STRUCTURE.md` Examples).

## Open items

None pending.
