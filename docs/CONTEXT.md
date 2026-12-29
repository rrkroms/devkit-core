# Context

> Type: Explanation | Status: Implemented | Verified against: 85e04d8

## Purpose and scope

A compact digest for AI agents: what this repository is, the behaviours that
must never be violated, and where to read further. It owns no new facts —
every statement links to the document that owns it.

## Definitions used in this file

- **Engine** — the PowerShell CLI shipped as the RMS package `devkit`
  (evidence: `src/DevKit.psd1`).
- **Workspace** — one `.devkit/` store per project root; always a private Git
  repository (evidence: `docs/PROJECT_SPEC.md`).

## The explanation

`devkit-core` is a universal, project-local development toolkit. It creates
and maintains one `.devkit/` workspace per project with a schema 2 config, a
generated agent layer, private-data collection with live links, a unified
inventory, a scoped Git gateway, catalogued skills and sanitized reports. The
installed ROMS runtime is the default engine; `portable` copies the engine
into the workspace (evidence: `README.md`, `docs/PROJECT_SPEC.md`).

The invariants an agent must not cross: no secret values stored (names only),
no product repository operations through the gateway, no unapproved
destructive, remote, credential or submodule operations, no scheduler or
daemon, no uploaded-content execution, no history rewrite without explicit
confirmation, and no product-specific names anywhere in the engine
(evidence: `docs/SECURITY.md`, `README.md` Safety).

Verification is suite-driven: pick the suite from `tests/README.md`, run
`Static` for docs and templates, run `All` before finishing; the suite builds
the real package and uses disposable fixtures (evidence: `docs/TESTING.md`).

Reading order for a new session: `docs/GLOSSARY.md` for vocabulary →
`docs/PROJECT_SPEC.md` for scope → `docs/ARCHITECTURE.md` for design →
`docs/STRUCTURE.md` for layout → the task's own document
(`docs/API_SPEC.md`, `docs/PRIVATE-DATA.md`, `docs/INVENTORY.md`,
`docs/COMMANDS.md`). The full map with purposes is
`docs/00_DOCS_INDEX.md`.

## Open items

- [PLANNED] Stable `0.4.0` packaging follow-up after the alpha cycle
  (evidence: `docs/PROJECT_SPEC.md` Open items).
