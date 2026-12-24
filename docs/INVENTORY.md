# Private-data inventory

DevKit keeps one project-private inventory at `.devkit/private/manifest.json`.
It records ordinary private tracked inputs and metadata for local-only files.
The product repository excludes the entire `.devkit` repository; the inventory
is never engine payload or product content.

## Manifest schema 3

`init` creates an empty schema 3 manifest and includes it in the initial private
DevKit commit. `setup` and `private collect` refresh its inventory. The manifest
has two collections:

- `entries`: existing collected-data lifecycle records used by
  `private verify`, `prune` and `restore`.
- `inventory`: the unified file and link inventory used by `devkit inventory`.

Schema 1 and 2 manifests are read without changing them. `inventory scan`
writes schema 3 while preserving `entries` and adding `inventory`. Existing
collected IDs, source/destination paths, hashes and lifecycle states are kept.
Collected storage and source links have related inventory records.

Every inventory record contains an ID, project-relative path, kind, class,
management model, tracking class, scope, optional link target, optional group,
SHA-256 when required, and size when applicable. `scope` is `shared` for
private tracked source and `machine` for local or unclassified data.

## Commands

```powershell
devkit inventory -Path C:\dev\my-project -InventoryAction scan
devkit inventory -Path C:\dev\my-project -InventoryAction list
devkit inventory -Path C:\dev\my-project -InventoryAction status
devkit inventory -Path C:\dev\my-project -InventoryAction verify
devkit inventory -Path C:\dev\my-project -InventoryAction register `
  -InventoryPath notes/custom.md -InventoryTracking product-excluded
```

- `scan` rebuilds the live inventory and writes the manifest. It does not stage
  or commit anything. Review and commit it through `devkit git` when ready.
- `list` prints tracking, management, kind and path for each recorded entry.
- `status` is read-only and reports differences between live and recorded state.
- `verify` is read-only and validates collected lifecycle data, manifest fields,
  hashes, links and tracking classes. It exits `2` on a violation.
- `register` explicitly classifies a project-relative file or directory:
  - `devkit-tracked` (alias `devkit-git`) records a path under `.devkit` for a
    later private commit; it stays `unclassified` until that commit.
  - `devkit-ignored` (alias `local-only`) adds a custom ignore rule to
    `.devkit/.gitignore` and never stages the content.
  - `product-excluded` adds the path to the appropriate product repository's
    local `.git/info/exclude` and refuses a path already tracked by product Git.
  - `external-link` records an existing link without following or copying its
    target. It persists across later scans.

`devkit validate` checks schema and inventory-entry structure. It does not
require every unclassified file to be committed. Use `inventory verify` when a
strict live-state check is required.

## Tracking classes

| Class | Meaning |
|---|---|
| `devkit-tracked` | Tracked in the independent private DevKit repository |
| `devkit-ignored` | Intentionally ignored by DevKit Git; metadata is still inventoried |
| `product-excluded` | Excluded from product Git by a local exclude rule |
| `product-tracked-violation` | A private candidate is tracked by product Git and needs owner action |
| `external-link` | External resource represented by a link, not copied content |
| `unclassified` | Tracking intent or actual state requires review; do not publish silently |

Management classes distinguish source, generated, collected, local overlays,
tracked tool templates, runtime artifacts, backups, mounts, audit data and
temporary files. Hashing is
used for source-like files where integrity matters. Generated, runtime, backup,
state and audit data use a volatile/no-hash policy. Links store targets rather
than following them to hash external content.

## Status results

`status` can report `missing`, `new-unregistered`, `hash-drift`, `link-drift`,
`class-drift`, `wrong-tracking-class`, `product-tracking-violation` and
`unclassified`. Resolve the cause and run `scan` before `verify`.

## Development-document defaults

The following complete names are development-private when present, using
case-insensitive matching:

```text
ROADMAP.md  TODO.md  TASK.md  TASKS.md  BACKLOG.md
PLAN.md  PLANS.md  AGENT.md  AGENTS.md  CONTEXT.md
WORKSPACE_CONTEXT.md  NOTES.md  DEV-NOTES.md
SCRATCH.md  SCRATCHPAD.md  DECISIONS.md
IMPLEMENTATION_GUIDE.md  ARCHITECTURE_CHECKLIST.md  _PLAN.md
*.private.md  *.local.md  plan/**  plans/**
```

`TASK_LIFECYCLE.md` and `TASK_SCHEDULER.md` are technical specifications, not
personal task files. `README.md`, `CHANGELOG.md`, `ARCHITECTURE.md`, public API
contracts and ordinary public `docs/` content are not automatically private.

The approved private outputs from `project-docs-manager` are `_PLAN.md`,
`ROADMAP.md`, `AGENTS.md`, `CONTEXT.md`, `DECISIONS.md`,
`IMPLEMENTATION_GUIDE.md` and `ARCHITECTURE_CHECKLIST.md`. Public
`00_DOCS_INDEX.md` must list only public documents; private documents need a
separate private index.

## Content review and recommendations

These files require content and audience review rather than automatic
classification:

```text
PROJECT_SPEC.md  SECURITY.md  PRIVACY.md  ENV.md
ACCOUNT_MANAGER.md  DATABASE_SCHEMA.md  OBSERVABILITY.md
DASHBOARD_SPEC.md  STRUCTURE.md  CONFIGURATION.md
DEVELOPMENT.md  TESTING.md
```

A runtime agent may recommend:

- `project-git` for public product behavior, contracts and contributor docs.
- `devkit-git` for unpublished requirements, internal plans, sensitive
  architecture or AI/development workflow details.
- `local-only` for machine-specific configuration and state.
- `blocked` for credentials, secret values or restricted content that must not
  enter prompts, logs, fixtures, model context or Git.
- `unclassified` when evidence is insufficient. Do not publish; ask the user.

Recommendations are not mutations. The user approves any collection,
registration, local-only decision or commit. Secret values are `blocked`, never
private tracked content. Private file contents must not be reproduced in the
recommendation.

## Links, datasets and secrets

Root `AGENTS.md`, `WORKSPACE_CONTEXT.md`, `.opencode` and `.openclaude` are
recorded as `product-excluded` links when their local excludes are present.
Configured private-doc targets, dataset mounts and collected source links are
also recorded without duplicating their storage content.

External datasets contribute mount entries only. Scans never follow external
links or enumerate, hash or copy their contents. Known secret containers are not
read for inventory content. Do not store secret values in the inventory or in
private Git.

## Registration and history

Use `inventory register` to classify a file without collecting it. Registration
validates the path, refuses known secret containers and product-tracked
candidates, and never silently stages or publishes content. It may add an
explicit local ignore/exclude rule as described above. A private commit is still
a separate approved `devkit git` operation.

Use `devkit private collect` for arbitrary files that need the full
source/link/hash lifecycle. Directly created private files can also be committed
through `devkit git` after review; that manual route does not create collected
lifecycle entries.

If a private candidate is already product-tracked, stop and ask the owner for an
untracking/history decision. An ignore rule does not untrack the file or erase
old history.
