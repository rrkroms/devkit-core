# Privacy

> Type: Reference | Status: Implemented | Verified against: 85e04d8

## Purpose and scope

This file owns what the engine collects, what it never collects, and how
private content is retained and deleted. Security controls are owned by
`docs/SECURITY.md`; the operational commands are described step by step in
`docs/PRIVATE-DATA.md`, which remains the detailed guide.

## Definitions used in this file

- **Private data** — user content that must not enter product Git, prompts,
  logs or reports.
- **Collected source** — a file moved into `.devkit/private` with a live link
  back at its original path.
- **External dataset** — a mounted folder the engine indexes by mount entry
  only, never by content.

## Specification

### Collected

- Private documents and files the user explicitly moves with `devkit private
  collect`: stored under `.devkit/private` inside the project's private Git
  repository, with source path, hash and lifecycle state recorded in
  `.devkit/private/manifest.json` (evidence: `docs/PRIVATE-DATA.md`).
- Inventory metadata: path, kind, class, tracking class, scope, link target,
  hash and size of private workspace files (evidence: `docs/INVENTORY.md`).

### Never collected

- Secret values: only environment-variable names are stored (evidence:
  `docs/PRIVATE-DATA.md`).
- External dataset contents: scans never follow external links or enumerate,
  hash or copy their contents; known secret containers are not read for
  inventory content (evidence: `docs/INVENTORY.md`).
- Anything about other projects: no project list or central registry exists
  (evidence: `README.md` Safety).
- Report content: sanitized reports exclude project paths, names, URLs,
  secrets and file contents (evidence: `README.md` Safety).

### Retention and deletion

| Data | Stored where | Deleted by |
|---|---|---|
| Collected sources | `.devkit/private` (private Git) | `devkit private prune` — a separate approved action that preserves and restores recorded targets with rollback |
| Inventory metadata | `.devkit/private/manifest.json` | rebuilt by `inventory scan`; entries lifecycle removed with prune |
| Backups | `.devkit/backups/` | retained for rollback of approved operations; never auto-purged by other commands |

(evidence: `docs/PRIVATE-DATA.md`, `docs/INVENTORY.md`, `README.md` Safety)

### Logging controls

Console output names operations, not private file contents; the gateway logs
operations with redacted remote URLs (evidence: `README.md` Safety, `docs/ARCHITECTURE.md`).

## Algorithms

None. Lifecycle behaviour is specified in `docs/PRIVATE-DATA.md`.

## Examples

Collecting `C:\dev\demo\notes\clients.md` moves the file into
`.devkit/private`, leaves a file link at the original path, records a hash in
the manifest and stages nothing to product Git; the original directory becomes
one entry-folder junction when the source is a directory (evidence:
`docs/PRIVATE-DATA.md` entry-folder description).

## Forbidden

- Reproducing private file contents in recommendations, logs, reports or
  prompts (evidence: `docs/INVENTORY.md`).
- Treating recommendations as collections; the user approves every mutation
  (evidence: `docs/INVENTORY.md`).

## Extension points

None. New private-data behaviour requires a `Private` suite update
(evidence: `tests/README.md`).

## Open items

None pending.
