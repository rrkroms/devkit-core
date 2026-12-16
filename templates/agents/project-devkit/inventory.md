# DevKit private-data inventory

Load for inventory scans, classification and tracking recommendations. The
inventory is `.devkit/private/manifest.json`, schema 3, and must stay out of
product Git and the engine.

## Commands and boundaries

- `devkit inventory -InventoryAction scan` rebuilds from filesystem and Git state.
  It writes the manifest but never commits it.
- `list` prints entries. `status` compares live and recorded state. `verify`
  checks collected lifecycle entries, hashes, links and tracking classes.
- Never read secret values or restricted uploads into model context. Mounts
  record links only; never enumerate external datasets or follow external links.
- Registration and commits are separate user decisions. Never silently move,
  stage, commit or publish a file.

## Register explicitly

`devkit inventory -InventoryAction register -InventoryPath <path>
-InventoryTracking <class>` classifies without collecting or committing:

- `devkit-tracked` / `devkit-git`: only under `.devkit`; remain `unclassified`
  until the user commits through `devkit git`.
- `devkit-ignored` / `local-only`: add a custom ignore to `.devkit/.gitignore`.
- `product-excluded`: add a local product exclude; refuse product-tracked files.
- `external-link`: record an existing link only; never follow its target.

Refuse secret containers, path traversal, Git metadata and tracked candidates.
Do not silently untrack a file.

## Recommend where a file belongs

Return one result with sanitized evidence; never reproduce private content.

- `project-git`: public behavior, contracts, architecture, contributor setup or
  testing docs with no sensitive content.
- `devkit-git`: unpublished requirements, internal plans, private architecture,
  sensitive schema/infrastructure or AI/development workflow details.
- `local-only`: machine-specific config, overlays, mounts, backups and audit
  state that should not be committed anywhere.
- `blocked`: credentials, secret values, raw uploads or restricted content that
  must not enter prompts, logs, fixtures, model context or Git.
- `unclassified`: insufficient evidence. Do not publish; ask the user.

Review `PROJECT_SPEC.md`, `SECURITY.md`, `PRIVACY.md`, `ENV.md`,
`ACCOUNT_MANAGER.md`, `DATABASE_SCHEMA.md`, `OBSERVABILITY.md`,
`DASHBOARD_SPEC.md`, `STRUCTURE.md`, `CONFIGURATION.md`, `DEVELOPMENT.md` and
`TESTING.md` by content and audience. Secret values are `blocked`, not private
tracked content. Public names/placeholders may be `project-git`; real
credentials are `blocked`.

## Development-private defaults

Use case-insensitive complete-name matching for `ROADMAP.md`, `TODO.md`,
`TASK.md`, `TASKS.md`, `BACKLOG.md`, `PLAN.md`, `PLANS.md`, `AGENT.md`,
`AGENTS.md`, `CONTEXT.md`, `WORKSPACE_CONTEXT.md`, `NOTES.md`, `DEV-NOTES.md`,
`SCRATCH.md`, `SCRATCHPAD.md`, `DECISIONS.md`, `IMPLEMENTATION_GUIDE.md`,
`ARCHITECTURE_CHECKLIST.md`, `_PLAN.md`, `*.private.md`, `*.local.md`, `plan/**`
and `plans/**`.

`TASK_LIFECYCLE.md` and `TASK_SCHEDULER.md` are technical specs, not task notes.
Do not mark every Markdown file private. Public `00_DOCS_INDEX.md` lists only
public docs; private docs need a separate index.

For arbitrary files, use `devkit private collect` or explicit registration after
review. If a candidate is already product-tracked, stop and ask the owner for an
untracking/history decision; ignoring it does not erase history. After a
tracking operation, run `devkit inventory scan` and the relevant verify commands.
