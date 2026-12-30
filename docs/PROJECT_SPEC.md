# Project specification

> Type: Explanation | Status: Implemented | Verified against: 85e04d8

## Purpose and scope

This file states what `devkit-core` is, who it serves, its requirements,
non-goals and success criteria. Design and behaviour live in
`docs/ARCHITECTURE.md`; release history lives in `CHANGELOG.md`.

## Definitions used in this file

- **Engine** — the PowerShell module and CLI shipped as the RMS package
  `devkit` (evidence: `src/DevKit.psd1`, `src/Core/Build-Package.ps1`).
- **Project** — a user directory that owns one `.devkit/` workspace.
- **Requirement** — an identifier below; the acceptance evidence is the test
  suite named in the `Covers` column of `tests/README.md`.

## The explanation

### Goals

- One universal, project-local DevKit engine: exactly one `.devkit/` instance
  per project root, no central project registry (evidence: `README.md`).
- Shipped and updated as a ROMS runtime package; the installed runtime is the
  default and `portable` is opt-in per project (evidence: `CHANGELOG.md`,
  `docs/CONFIGURATION.md`).
- Generated agent layer with a lean always-loaded prompt and on-demand task
  context (evidence: `templates/AGENTS.core.md`, `docs/ARCHITECTURE.md`).
- Private data, inventory, scoped Git gateway, skills and sanitized reports as
  first-class features (evidence: `docs/PRIVATE-DATA.md`, `docs/INVENTORY.md`,
  `docs/COMMANDS.md`).

### Requirements

| ID | Requirement | Evidence |
|---|---|---|
| REQ-001 | `devkit init` creates a schema 2 `.devkit/config.json`, the project profile and the initial private Git commit. | `README.md` Quick start; `Core` suite |
| REQ-002 | Engine modes are `system` (default) and `portable`; schema 1 configs are rejected. | `docs/CONFIGURATION.md`; `Schema` suite |
| REQ-003 | Runtime commands are refused from a core checkout (role detection). | `docs/ARCHITECTURE.md` Roles; `Core` suite |
| REQ-004 | Every `.devkit` Git operation is routed through the scoped gateway; the product repository is never operated on through it. | `docs/ARCHITECTURE.md`; `Git` suite |
| REQ-005 | Private collect, prune and restore move data into `.devkit/private` with live links, hashing and rollback; secret values are never stored. | `docs/PRIVATE-DATA.md`; `Private` suite |
| REQ-006 | The unified inventory records file/link state and classifies tracking with `scan`, `status`, `verify` and `register`. | `docs/INVENTORY.md`; `Private` suite |
| REQ-007 | Workspace sync operations are read-only by default and approval-gated for mutations; only explicitly confirmed `rebase` rewrites history. | `docs/COMMANDS.md`; `Sync` suite |
| REQ-008 | Skills install from a catalogued Git source. Entries pin a full commit SHA, optionally tracking `latest-stable` release tags; the resolved commit, tag and tree hash are recorded in `skills/lock.json`. | `templates/skills/catalog.json`; `Core` suite |
| REQ-009 | Reports are sanitized locally; posting to the default GitHub target requires `-Approve` and an available, authenticated `gh`. | `docs/COMMANDS.md`; `Reports` suite |
| REQ-010 | `devkit update` upgrades a portable engine through staging with restore-on-failure, comparing versions by SemVer 2.0.0 precedence. | `CHANGELOG.md`; `Core` suite |

### Non-goals

- No central registry or project list; no telemetry; no background scheduler,
  daemon or unattended polling loop (evidence: `README.md` Safety section).
- No secret storage: only environment-variable names are recorded
  (evidence: `docs/PRIVATE-DATA.md`).
- No product-specific names, paths or contracts inside the engine
  (evidence: `README.md`).
- No automatic malware or workflow decisions; destructive, remote, credential
  and submodule operations stay approval-gated (evidence: `docs/ARCHITECTURE.md`
  Safety boundaries).

### Success criteria

- All ten requirements hold, proven by the suite table in `tests/README.md`
  (the full run currently reports 2305 passing checks; evidence:
  `CHANGELOG.md` release notes and the suite's `PASSED` summary).
- A first-time user reaches a validated project with only `README.md` and
  `docs/GETTING-STARTED.md` open (see the worked example below).

## Alternatives considered

- A global home directory (`~/.devkit`) instead of project-local stores was
  rejected: it creates a central registry and cross-project coupling. The
  retired environment configuration is rejected by the test suite (evidence:
  `tests/cases/09-static.ps1` stale-string list).
- Vendoring the engine into product repositories was rejected in favour of the
  installed runtime plus opt-in portable mode (evidence: `CHANGELOG.md`).
- Treating plans and internal notes as engine payload was rejected; the
  repository keeps planning material out of the engine and docs entirely.

## Worked example

A maintainer clones this repository, runs `pwsh -NoProfile -ExecutionPolicy
Bypass -File src\Core\Build-Package.ps1`, installs the built package with
`roms install`, then in a plain project runs `devkit init -Path C:\dev\demo
-WorkspaceKind plain`, edits `.devkit/config.json`, runs `devkit setup -Path
C:\dev\demo` and `devkit validate -Path C:\dev\demo`. REQ-001, REQ-002 and
REQ-004 are exercised; `validate` exiting 0 is the success criterion, and a
later `roms update` plus `devkit update` exercises REQ-010.

## Open items

- [PLANNED] Promote the `0.4.0-alpha.1` prerelease to a stable `0.4.0` once
  the alpha feedback cycle completes (evidence: `CHANGELOG.md`).
- No other requirements are pending; changes land with matching suite updates
  per `tests/README.md`.
