# DevKit private-data inventory

Load this file for inventory scans, content classification and tracking
recommendations. The inventory is `.devkit/private/manifest.json`, schema 3.
It contains ordinary private inputs and metadata for local-only files. It never
belongs in the product repository or the installed engine.

## Commands and boundaries

- `devkit inventory -InventoryAction scan` rebuilds the inventory from live
  filesystem and Git state. It updates the manifest but never commits it.
- `list` prints recorded entries. `status` compares live and recorded state.
- `verify` checks collected lifecycle entries, hashes, links and tracking
  classes. After resolving differences, run `scan` before `verify`.
- Never read secret values, credential stores or restricted uploads into model
  context. Mount entries record links only; never enumerate external dataset
  contents. Do not follow external links during a scan.
- Registration and commits are separate user decisions. Use `devkit git` for
  private commits and the normal product workflow for public documents. Never
  silently move, stage, commit or publish a file.

## Recommend where a file belongs

Return one result with sanitized evidence and, when useful, a file/line
reference. Do not reproduce private content in the response.

- `project-git`: public product behavior, contracts, architecture, contributor
  setup or testing documentation with no sensitive content.
- `devkit-git`: unpublished requirements, internal plans, private architecture,
  sensitive schema/infrastructure or AI/development workflow details.
- `local-only`: personal or machine-specific configuration, overlays, mounts,
  backups and audit state that should not be committed anywhere.
- `blocked`: credentials, secret values, raw uploads or restricted content that
  must not enter prompts, logs, fixtures, model context or Git.
- `unclassified`: insufficient evidence. Do not publish; ask the user.

Review `PROJECT_SPEC.md`, `SECURITY.md`, `PRIVACY.md`, `ENV.md`,
`ACCOUNT_MANAGER.md`, `DATABASE_SCHEMA.md`, `OBSERVABILITY.md`,
`DASHBOARD_SPEC.md`, `STRUCTURE.md`, `CONFIGURATION.md`, `DEVELOPMENT.md` and
`TESTING.md` by content and intended audience. Secret values are `blocked`, not
merely private. Public names/placeholders may be `project-git`; local values or
real credentials are `blocked`.

## Development-private defaults

Use case-insensitive complete-filename matching for `ROADMAP.md`, `TODO.md`,
`TASK.md`, `TASKS.md`, `BACKLOG.md`, `PLAN.md`, `PLANS.md`, `AGENT.md`,
`AGENTS.md`, `CONTEXT.md`, `WORKSPACE_CONTEXT.md`, `NOTES.md`, `DEV-NOTES.md`,
`SCRATCH.md`, `SCRATCHPAD.md`, `*.private.md`, `*.local.md`, `plan/**` and
`plans/**`. Also treat `_PLAN.md`, `DECISIONS.md`, `IMPLEMENTATION_GUIDE.md` and
`ARCHITECTURE_CHECKLIST.md` as development-private.

`TASK_LIFECYCLE.md` and `TASK_SCHEDULER.md` are technical specifications, not
personal task notes. Do not mark every Markdown file private. Public
`00_DOCS_INDEX.md` must list only public documents; private documents need a
separate private index.

For arbitrary files, use `devkit private collect` or explicit registration
after review. If a private candidate is already product-tracked, stop and ask
the owner for an untracking/history decision; ignoring it does not erase history.
After a tracking operation, run `devkit inventory scan`, `devkit private verify`,
`devkit inventory verify` and `devkit validate` as appropriate.
