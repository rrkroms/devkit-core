# 005 - Private development continuity and tool configuration sharing

> Status: Purpose, full context, dual-mode workspace-state design and complete
> private-data inventory requirement approved through 2026-12-16. Phase 1
> (unified inventory foundation) approved and in progress. Later phases are not
> implementation-approved.
> Release: owner-set. Do not change `VERSION`, create tags, push or publish from
> this plan without explicit owner approval.
> Baseline: plan 004 is complete at `c33afcc`; this plan is the durable handoff
> for the next design discussion, not a rewrite of plan 004.

## 1. Purpose of this document

This is the full-context handoff for a new maintainer session. It records what
DevKit is for, what has already been implemented and verified, which statements
are current behavior rather than proposals, and which two design topics still
need decisions:

1. Coordination between the product Git lifecycle and the independent private
   `.devkit` Git lifecycle.
2. Optional tracking and reproduction of shareable tool/agent configuration
   without tracking generated output or machine-local state.

Read this file before changing the engine. Do not infer implementation approval
from the owner's approval of the privacy goals and current explanations.

## 2. Primary purpose of DevKit

DevKit's central purpose is to let a project use development-private material,
including AI-assisted development infrastructure, without accidentally placing
that material in the product repository's public history.

DevKit also generates and validates the local AI development environment, but
that is subordinate to the private/product data boundary.

There are two broad kinds of project data:

### Product data

Material intended for the product repository, for example:

- Product source and public tests.
- `README.md`, `CHANGELOG.md`, public architecture and specifications.
- Public contributor and release documentation.

### Development-private data

Material that helps development but is not necessarily intended for the
product's public history, for example:

- Unpublished roadmaps, developer plans and private notes.
- Private documentation and deliberately private project inputs.
- AI-agent definitions, instructions and evidence of an AI-assisted workflow.
- Local tool configuration, generated agent files, scratch files and audit logs.

The owner's concern is not limited to secrets. `AGENTS.md`, `.opencode/`,
`.openclaude/` and related files can reveal AI usage, private workflows,
repository structure and development plans. DevKit must support their local use
without requiring their publication as product content.

Private data is not automatically suitable for a private commit either. There
are two distinct treatments:

- **Private tracked inputs:** deliberately preserved in the independent
  `.devkit` Git repository and optionally published only to an owner-approved
  private remote.
- **Machine-local data:** deliberately ignored by both product and DevKit Git
  because it is generated, personal, machine-specific, temporary or a backup.

Credentials, API keys, tokens and similar secrets are never made acceptable by
this model. DevKit records secret names, not secret values. Private datasets
must not be copied into Git.

## 3. What DevKit is and is not

DevKit is a universal, project-local bootstrapper and validator for AI-assisted
development environments, with an independent private development repository.

It:

- Reads `.devkit/config.json` and project profiles.
- Installs pinned skills.
- Generates project instructions and per-tool agent/config layouts.
- Preserves approved user content through profile overlays.
- Maintains the product/DevKit exclusion boundary.
- Provides a scoped, approval-gated Git gateway for `<project>/.devkit` only.
- Runs only when invoked. There is no daemon, scheduler or polling loop.

It does not:

- Build, deploy or host the product or an AI model.
- Operate product-repository Git state.
- Configure remotes or push automatically.
- Guarantee anonymity or prevent every possible inference of AI usage.
- Erase existing public history or undo disclosures that already happened.
- Prevent a user from deliberately force-adding or publishing private content.
- Automatically convert arbitrary agent definitions between incompatible tools.
- Store secrets or execute uploaded/untrusted content.

## 4. Non-negotiable boundaries

- Keep one independent `.devkit` Git repository per project. It is not a
  submodule, gitlink or tracked product path and has no central registry.
- The product repository uses local `.git/info/exclude` for `/.devkit` and
  generated root AI files. Private builder paths must not be added to a public
  tracked `.gitignore`.
- `AGENTS.md`, `WORKSPACE_CONTEXT.md`, `.opencode/` and `.openclaude/` are
  generated local artifacts and are excluded from the product repository.
- The project DevKit Git gateway operates only on `<project>/.devkit`, never on
  the product repository.
- A `.devkit` remote, if any, must be selected and access-controlled by the
  owner. DevKit never creates a remote or pushes automatically.
- If private content was previously committed or published, ignoring it does
  not untrack it or erase history. Untracking and any history decision require
  explicit owner action. Never rewrite history automatically.
- Broad product commands such as `git clean -fdx` can delete ignored `.devkit`
  content. DevKit cannot make destructive product Git commands safe.
- Keep Windows PowerShell 5.1 and PowerShell 7+ compatibility.
- Keep engine source, templates and tests universal. No product-specific names,
  private plans, repository facts or secrets belong in the engine.
- Use `tools/`, never `harvesters/`, for integration layout. In conversation,
  "harvester" is understood as the user's term for an AI tool/CLI.
- Runtime commands are refused from the `devkit-core` authoring checkout. Build
  and extract the package, then use the extracted or installed runtime.
- Do not add a scheduler, background daemon, unattended polling loop or Task
  Scheduler entry.
- Do not commit, tag, push, publish or choose a version bump without explicit
  owner approval. Any later implementation follows one phase per commit with
  `Tests:` and `Verification:` evidence and a full-suite run before each commit.

## 5. Completed implementation baseline

Branch at the time of capture: `feat/runtime-package`.

Relevant commits, oldest to newest:

- `c80d2fb` — lean prompts and on-demand project-devkit task context.
- `f5a721a` — explicit core-maintainer agent context rule.
- `0831c0b` — plan 004 added.
- `d7e3c5d` — phase 1: canonical agent folders.
- `23331b6` — phase 2: registry-driven tool folders.
- `c33afcc` — phase 3: staged existing-tool-folder migration.

Plan 004 and its definition-of-done checklist are complete.

Final verification:

- PowerShell 7 full suite: **1018 checks passed**.
- Windows PowerShell 5.1 Core suite: **441 checks passed**.
- PowerShell 7 Static suite: **114 checks passed**.
- `VERSION` and `src/DevKit.psd1` remain **0.4.0**.
- Rebuilt `build/devkit-0.4.0.rms` with the official ROMS builder and installed
  it to `C:\roms\devkit`.
- Package SHA-256:
  `CDE4C7DA817DC96CD2662AC7909FE2BB8E862EB9EBEAC98E5DDD1142DF67F687`.
- Fresh installed-runtime project passed `init`, `setup` and `validate` with
  OpenCode and OpenClaude enabled.
- `opencode --standalone debug agents` and
  `openclaude agents --setting-sources project` each found `backup-coder`,
  `documentation-manager`, `project-coder`, `project-devkit` and `researcher`.
  No nested task-context file was registered as an agent.
- No tags, pushes or release publication were performed. The ROMS-util `.bat`
  shim BOM issue was deliberately left untouched.

## 6. Current generated and source layout

Canonical engine agent folders:

```text
templates/agents/<agent>/
├── AGENT.md                  # OpenCode variant
├── AGENT.openclaude.md       # OpenClaude variant
└── <topic>.md                # optional on-demand task procedures
```

Packaged `templates/tools.json` drives generic generation. Setup produces:

```text
.devkit/generated/
├── AGENTS.md
├── WORKSPACE_CONTEXT.md
├── agents/<agent>/
├── skills/<skill-id>/
├── tools.json                # output only; never an input
└── tools/<tool-id>/
    ├── <tool config>
    ├── agents/<agent>.md
    └── skills -> ../../skills
```

Root `.opencode` and `.openclaude` link to their generated tool folders.
Definition-file links may fall back to byte-identical copies. Shared-skills copy
fallbacks are validated by whole-tree content hashes. Generated links use
normalized absolute targets, so moving a project requires rerunning setup.

Agent formats are not considered interchangeable. OpenCode and OpenClaude can
require different frontmatter and different bodies. DevKit routes explicit
variants; it does not render or infer a universal agent format. An
`agent.json` renderer and automatic body conversion are out of scope unless a
future owner-approved design says otherwise.

## 7. Current tracking model

Product repository exclusions are maintained in local `.git/info/exclude` and
normally cover `/.devkit`, generated root instruction files and enabled root
tool links.

The required `.devkit/.gitignore` entries are:

```text
/engine/
/generated/
/mounts/
/state.json
/config.local.json
/backups/
/reports/git.log
/reports/*.tmp
/private/.staging/
/private/*.tmp
/skills/*/
/profile/tools/
```

Normally tracked private inputs in `.devkit` Git:

- `config.json` and `.gitignore`.
- `profile/AGENTS.md`, `profile/CONTEXT.md` and `profile/repos/`.
- `profile/agents/*.md`, currently OpenCode-only.
- `profile/skills/`, shared as neutral project skills.
- `private/`, except staging and temporary files.
- `skills/lock.json`.
- Sanitized `reports/*.md`.

Ignored by both repositories:

- `generated/`: deterministic setup output; tracking causes drift, conflicts
  and machine-specific absolute links.
- `engine/`: copied runtime installed by ROMS or `devkit update`; it is a
  versioned artifact, not project source.
- `profile/tools/`: local user/tool overlays that can contain personal,
  machine-specific or tool-version-specific settings.
- `backups/`: point-in-time safety copies, not source or a remote archive.
- `mounts/`: links to local datasets whose targets are not portable and must not
  be copied into Git.
- `state.json`: generated timestamps, config hashes and resolved link state.
- `config.local.json`: intentionally machine-local configuration.
- `reports/git.log`: local append-only audit history, distinct from sanitized
  Markdown reports.

Setup adds required ignore entries. Validation rejects missing entries and
ignored paths that have nevertheless been tracked. It does not silently untrack
content. Setup can create the optional initial DevKit commit, but it does not
routinely commit or push later changes.

## 7A. How runtime classifies private project data and accepts user files

The runtime does not inspect file content and infer that a file should move from
product Git to private DevKit Git. It uses three explicit sources of knowledge:

1. **Repository and path boundaries.** Product Git excludes the entire
   independent `.devkit` repository and generated root AI links. DevKit Git
   tracks known input locations such as `profile/`, `private/`, `config.json`,
   `skills/lock.json` and sanitized reports, while the required ignore list
   excludes generated and machine-local paths.
2. **Declarative `.devkit/config.json`.** `instructions.profile` and
   `instructions.context` locate agent/context sources. `privateData.docs`
   declares a private docs `source`, workspace `target` and `required` state.
   `privateData.datasets[]` declares external mount sources, targets and
   `read`/`deny`/`write` access. `privateData.secrets` contains environment
   variable names only. These settings drive setup links, local product excludes
   and generated OpenCode permissions. They are not a general arbitrary-file
   tracking allowlist.
3. **The collected-data manifest.** `devkit private collect` is the explicit
   operation for adding an arbitrary existing file or directory to the private
   store. It writes `.devkit/private/manifest.json` with source, destination,
   kind, size, SHA-256, timestamps and link state. That manifest, not a
   `privateData.files[]` config array, is the current record of collected units.

### Config-managed private sources

Private docs are normally stored under `.devkit/private/docs` and linked to a
workspace target. Datasets remain external and are mounted by link rather than
copied. Secret values are never stored. The config itself is tracked privately
inside `.devkit` and excluded from product Git.

A `folders` entry with `exclude: true` can exclude another product/workspace
path locally, but that alone does not make the path private DevKit-tracked data.
Moving data into the private store requires the explicit collection or manual
private-commit workflow below.

### Adding an arbitrary user file

For an existing product/workspace file, the deliberate workflow is conceptually:

```powershell
devkit private -Path <project> -PrivateAction collect `
  -PrivateSource <source-path> `
  -PrivateDestination <relative-path-under-.devkit/private> `
  -Approve
```

The collector:

1. Resolves the source and destination and refuses a destination outside
   `.devkit/private`.
2. Refuses a source already tracked by its product repository, known secret
   containers/patterns, unsafe or over-limit content, and conflicting
   destinations.
3. Stages and hash-verifies the copy, then replaces the original with a link into
   the private store and adds the original path to the appropriate local product
   exclude.
4. Writes the manifest entry and commits the collected destination plus manifest
   through the private DevKit Git workflow after approval.

The original path remains usable through the link, while the content and its
history belong to the independent private repository. `devkit private verify`
checks the stored hash and link state.

A user may also create a file directly under `.devkit/private/` or another
non-ignored tracked profile location and deliberately stage/commit it through
`devkit git`. DevKit does not automatically stage it. This manual route does not
create a collected manifest entry; use `collect` when source/link/hash lifecycle
management is required.

User data must never be added to `C:\roms\devkit` or `.devkit/engine`. Those are
runtime artifacts, not private project storage.

### Effect on sync and reset

A committed private file is represented by the private HEAD in the workspace
checkpoint. `sync reset -Scope product` leaves it untouched. An uncommitted new
file makes adoption preflight dirty and is not part of the checkpoint. Local
ignored data is handled separately by `-PreserveLocal`.

Approved on 2026-12-15: arbitrary user files continue to use `private collect`
plus its manifest. No declarative `privateData.files[]` schema is added by this
plan.

## 7B. Approved complete private-data inventory

The owner requires one complete inventory of every known private data file,
including ordinary private tracked files and local-only files. The current
collected-only manifest is therefore insufficient and must be upgraded, not
merely documented as if it already satisfied this requirement.

### Authoritative inventory

Upgrade `.devkit/private/manifest.json` in place with a new versioned schema and
an explicit migration that preserves existing collected entries, hashes, source
and destination paths, kinds, link types and lifecycle states. Do not create a
competing `inventory.json` authority and do not add a declarative
`privateData.files[]` allowlist. `private collect` remains one registration route
into the unified inventory.

The inventory is built and verified from live filesystem and Git state:

- Recursive `.devkit` project-data enumeration, excluding `.git` internals.
- Product and DevKit Git indexes and local exclude state.
- `.devkit/config.json` and existing collected entries.
- Known generated, runtime, backup, audit and local-only paths.
- Explicit user registration.

It is not a static hand-written list. Scan/status operations compare the live
view with the recorded inventory and report missing, new-unregistered,
hash-drift, link-drift, wrong-tracking-class, product-tracking-violation and
unclassified states.

### Entry model

Every known file has its own record containing the applicable fields:

- Project-relative path and stable ID/group relationship.
- File, directory or link kind.
- Private class such as agent instructions, private docs, collected data, tool
  config, generated config, runtime artifact, local overlay, backup, mount or
  audit data.
- Management class such as source, generated, collected, local-overlay, mount,
  runtime, backup or audit.
- Tracking class such as `devkit-tracked`, `devkit-ignored`,
  `product-excluded`, `product-tracked-violation`, `external-link` or
  `unclassified`.
- Source/destination and link target where applicable.
- Content hash when required for integrity, or a defined volatile/no-hash
  policy for generated, state and audit data.

A collected directory may retain a logical group entry for prune/restore
lifecycle operations, but each known file beneath it also has an inventory
record associated with that group. Link entries are distinct from their storage
entries so content reached through multiple links is not duplicated.

Known secret containers are never read for content, copied or hashed for the
inventory. They may be represented only by a blocked/safety status that does not
expose secret values. The inventory itself stays inside the private repository
and is never copied into the RMS package or product repository.

### External dataset boundary

External datasets contribute mount entries only. Record source/target, access,
link type and mount state. Do not recursively enumerate, hash or copy external
dataset contents by default. Never follow mount or other external links during
an inventory scan. Any future recursive external metadata scan requires a
separate explicit design with privacy, size and link limits.

### Command and reconciliation model

Add a reviewed command surface conceptually equivalent to:

```powershell
devkit inventory -InventoryAction scan
devkit inventory -InventoryAction list
devkit inventory -InventoryAction status
devkit inventory -InventoryAction verify
devkit inventory -InventoryAction register
```

- `scan` builds the current view without following external links.
- `list` exposes the recorded inventory through the private workflow.
- `status` reports live-versus-recorded differences.
- `verify` checks hashes, links, tracking classes, product-tracking violations
  and collected lifecycle invariants.
- `register` explicitly classifies a newly discovered file as `devkit-tracked`,
  `devkit-ignored`, `product-excluded`, `external-link` or `generated`.
  Registration does not silently stage or commit content.

Known private paths are classified by existing rules. Collected and configured
paths use their existing metadata. An arbitrary untracked file is reported as
`unclassified`, not assumed private. The user must collect, exclude or register
it. Complete inventory therefore means complete known-private coverage plus
visible reporting of unclassified candidates, not magical confidentiality
detection.

### Sync and reset integration

Workspace checkpoints include an inventory revision or metadata digest. Ignored
local files are not committed to the private working branch, but their inventory
metadata participates in the checkpoint and `-PreserveLocal` planning.

Reset behavior is class-specific:

| Class | Restoration behavior |
|---|---|
| `devkit-tracked` source | Restore through private Git |
| `devkit-ignored` local overlay | Restore from the approved local snapshot |
| `product-excluded` collected source | Preserve or recreate its recorded link |
| `generated` | Regenerate through `devkit setup` |
| `engine` | Reinstall or update through runtime commands |
| `mount` | Recreate the link without copying the dataset |
| `backup` | Preserve; never silently prune |
| `audit` | Preserve or append |

A product-only reset leaves the private inventory and private working branch
untouched. A workspace reset restores Git state, restores protected local
entries, recreates links, runs setup and then verifies both the inventory and
ordinary DevKit validation.

### Inventory implementation and tests

Implement inventory foundations before relying on them for reset:

1. Schema migration and read-only scan/list/status/verify.
2. Explicit registration and unclassified-file reconciliation.
3. Checkpoint digests and class-specific reset/preservation integration.
4. Agent vocabulary, autonomous-mode restrictions and user documentation.

Tests must cover schema 1/2 migration, ordinary tracked files, local-only files,
collected files and directories, generated and runtime files, link preservation,
unclassified files, product-tracking violations, blocked secret content, mount
non-enumeration, reset scopes, duplicate-link avoidance and PowerShell 5.1.
The existing private collect/verify/prune/restore tests must remain green.

## 7C. Approved development-document template and docs-manager research

The unified inventory must cover development-only documents in the product
worktree, not just `.devkit` artifacts. These files help development but are not
necessarily product source or suitable for public history.

### Default private-document filename rules

When present, classify these as development-private by default, using
case-insensitive complete-filename or complete-path-segment matching rather than
substring matching:

```text
ROADMAP.md
TODO.md
TASK.md
TASKS.md
BACKLOG.md
PLAN.md
PLANS.md
AGENT.md
AGENTS.md
WORKSPACE_CONTEXT.md
NOTES.md
DEV-NOTES.md
SCRATCH.md
SCRATCHPAD.md
*.private.md
*.local.md
plan/**
plans/**
```

`README.md`, `CHANGELOG.md`, `ARCHITECTURE.md`, licences, public security and
contributor policies, public specifications and ordinary public `docs/` content
do not become private merely because they are Markdown. Already product-tracked
private candidates require an explicit owner untracking/history decision; an
ignore rule alone does not protect old history.

### `project-docs-manager` research

The reviewed `project-docs-manager` skill defines 41 catalog documents plus its
working `_PLAN.md`. The owner approved these seven outputs as private by
default:

| File | Classification reason |
|---|---|
| `_PLAN.md` | Temporary generation checklist, approvals, profile, aliases and targets; not product documentation |
| `ROADMAP.md` | Planned work, milestones and future enhancements |
| `AGENTS.md` | AI-agent workflow, commands and rules |
| `CONTEXT.md` | Compact project digest and reading order intended for AI agents |
| `DECISIONS.md` | Internal decision history, rationale, alternatives and trade-offs |
| `IMPLEMENTATION_GUIDE.md` | Build order, phases and implementation strategy |
| `ARCHITECTURE_CHECKLIST.md` | Working acceptance and sign-off checklist |

`ROADMAP.md` and `AGENTS.md` overlap the general template and must not be
duplicated in the inventory.

Do not overmatch technical specifications. `TASK_LIFECYCLE.md` and
`TASK_SCHEDULER.md` describe runtime behavior, not personal task/todo planning,
so they are public technical documents unless separately registered. Other
catalog files, including API specs, state machines, data contracts and public
architecture, remain public by default when that is their intended audience.

`PROJECT_SPEC.md`, `SECURITY.md`, `PRIVACY.md`, `ENV.md`,
`ACCOUNT_MANAGER.md`, `DATABASE_SCHEMA.md`, `OBSERVABILITY.md`,
`DASHBOARD_SPEC.md`, `STRUCTURE.md`, `CONFIGURATION.md`, `DEVELOPMENT.md` and
`TESTING.md` require content/audience review rather than automatic public or
private classification. The runtime agent must recommend `project-git`,
`devkit-git`, `local-only`, `blocked` or `unclassified` with sanitized evidence
and an explicit user decision before any move or commit. Secret values and
restricted evidence remain prohibited in every case.

### Private output and index rules

The privacy-aware docs workflow uses private sources rather than writing private
content directly into public product paths:

- `AGENTS.md` source: `.devkit/profile/AGENTS.md`; the product root contains only
  a generated excluded link.
- `CONTEXT.md` source: `.devkit/profile/CONTEXT.md`, or
  `.devkit/private/context/CONTEXT.md` when private docs are enabled.
- `_PLAN.md`, `ROADMAP.md`, `DECISIONS.md`, `IMPLEMENTATION_GUIDE.md` and
  `ARCHITECTURE_CHECKLIST.md`: `.devkit/private/docs/` or another explicitly
  selected private-docs location.
- Other development-only documents: collect/register them into the private
  store and preserve their original path only as an excluded link when needed.

A public `00_DOCS_INDEX.md` lists only public documents. Private documents need
a separate private index so private names are not leaked through a public index.

Inventory fixtures must cover case variants, full-name versus substring
matching, the `TASK_*` technical-spec exception, private output paths, public
index exclusion, already-tracked private candidates and all seven approved
`project-docs-manager` outputs.


A real enabled `.opencode` or `.openclaude` folder requires explicit migration:

- `setup -DryRun` reports the plan without changing files.
- Plain `setup` stops before changes and prints the `setup -Force` command.
- A tracked real folder stops first with an untrack instruction.
- An existing overlay destination is never merged or overwritten.

Approved migration:

1. Backs up the complete real folder under `.devkit/backups/`.
2. Stages `.devkit/profile/tools/<tool-id>/`.
3. Skips managed links and byte-identical generated agents/skills, but copies
   effective config content even when linked into generated state.
4. Preserves custom agents, skills, config and arbitrary entries such as
   `command/` and `plugins/`.
5. Generates and validates replacements while the real root remains usable.
6. Verifies a temporary root link, moves the original into the backup and
   activates the link.
7. Removes migration-created overlays/temp links and restores the original on
   failure.

Overlay agents stay scoped to their owning tool. Enabled overlay skills join
the shared tree; disabled overlays contribute nothing. Different content for an
existing agent or skill ID stops setup; identical duplicates collapse. Nested
overlay agent directories are preserved but not linked for discovery.

## 9. Current product/Git lifecycle behavior

The product repository and `.devkit` repository do not communicate or
synchronize branches, resets, tags, commits or remotes automatically.

- Creating, switching or resetting a product branch does not change `.devkit`.
- Creating, switching or resetting a `.devkit` branch does not change product
  files.
- Product push and private DevKit push are independent owner decisions.
- There is no public gitlink, product commit pin, cross-repository atomic
  transaction or automatic branch pairing in the current engine.
- After selecting different private inputs, the developer runs `devkit setup`
  and `devkit validate` to regenerate the local environment.

If private data must vary by product branch, the currently documented approach
is a manual convention such as matching branch names or private tags, followed
by setup and validation. Exact historical pairing requires an owner-maintained
association; it is not engine-enforced.

## 10. Current tool configuration sharing behavior

Tracked today:

- Neutral `.devkit/profile/agents/*.md`: OpenCode only.
- Neutral `.devkit/profile/skills/`: shared project skills.
- Other reviewed files under `profile/` that are not ignored, although arbitrary
  directories are not automatically interpreted as tool configuration.

Local-only today:

- `.devkit/profile/tools/<tool-id>/agents/`: owning tool only.
- `.devkit/profile/tools/<tool-id>/skills/`: shared only when the owning tool is
  enabled.
- Tool overlay config files and arbitrary entries such as `command/` and
  `plugins/`.

There is no automatic tracked tool-template layer in the current runtime. A
path such as `.devkit/profile/tool-templates/<tool-id>/` was discussed only as a
possible project-owned convention. The current generator does not consume it.
A manual workaround is to keep reviewed source templates in a tracked,
non-ignored profile location, copy them into the local overlay on a new machine,
and run setup. This must not be described as automatic engine behavior.

On a new system today: install the runtime, restore the private `.devkit`
repository, restore any manually maintained tool templates into the local
overlay, configure machine-local paths, run setup, and validate. Generated and
engine content is reconstructed rather than tracked.

## 11. Design topic A - workspace Git coordination

### Approved operating model on 2026-12-15

The owner approved **both** of these workflows:

1. **Direct Git plus on-demand adoption.** The user or an appropriately
   authorized agent uses ordinary Git for daily product or private work. When a
   compatible checkpoint is wanted, `devkit sync status` reports drift and
   `devkit sync adopt -Approve` records the current state. DevKit does not watch
   or mirror raw Git commands in the background.
2. **Coordinated operations through one gateway.** The user runs `devkit sync`
   and the gateway operates on the affected product and/or private repositories,
   verifies the result, and records the compatible workspace state.

The existing `devkit git` command remains scoped to `.devkit` only, and raw
`git` remains single-repository. Do not replace the ordinary Git executable.
The `project-devkit` agent remains private-only; `devkit sync` is an
owner/product workflow and does not widen that agent's product Git permissions.

### Workspace repositories

A workspace can contain:

- A product root or superproject.
- Configured product child repositories or submodules.
- The independent private `.devkit` repository.

There is no public gitlink to `.devkit` and no central registry. Product child
repositories retain independent histories and root gitlinks. Casual
`git submodule update --remote` remains prohibited. Detailed child-pin alignment
is still under discussion and is not implementation-approved.

### Compatible workspace-state metadata

The old requirement for an empty private counterpart commit after every product
commit is superseded. Normal product and private branches do not need artificial
commits merely to prove compatibility.

Instead, an append-only private metadata history, conceptually
`refs/devkit-sync/state`, records compatible workspace checkpoints. This is
private metadata, not a public product pointer and not a normal private working
branch. A checkpoint records at least:

- Product root HEAD and branch.
- Each configured product child HEAD and branch, plus root gitlink expectations
  where applicable.
- Private `.devkit` HEAD and branch.
- Operation type, affected repositories, timestamp and parent checkpoint.
- Enough information to distinguish product-only, private-only and combined
  changes for later merge/cherry-pick scoping.
- The unified inventory revision or metadata digest, including local-only file
  classifications and link state without committing local-only contents.

After a product-only operation, the private working branch does not move; the
metadata records that its current HEAD is compatible with the new product state.
After a private-only operation, product branches do not move. After a combined
operation, all affected repository HEADs and the new checkpoint are recorded.

The metadata history is append-only. Reset creates a new checkpoint describing
the restored state rather than deleting the audit trail. Exact metadata ref
layout, JSON schema, concurrency handling, push/fetch refspecs and recovery from
metadata-write failure still require implementation specification.

### Direct Git drift and adoption

Raw Git operations are detected the next time status/setup/validation or a sync
command inspects the repositories. Status compares current HEADs, branches,
tracked dirtiness, in-progress operations and root/child pins with the latest
checkpoint. It can report `paired`, `unpaired`, `external-change`, `dirty`,
`operation-in-progress`, `ambiguous` or pin drift.

`devkit sync adopt`:

1. Requires clean staged and unstaged tracked trees in every repository included
   in the checkpoint. Ignored local files may remain and are not committed, but
   their unified-inventory metadata is captured for preservation planning.
2. Requires no merge, rebase, cherry-pick or related operation in progress.
3. Anchors only the current product, configured child and private HEADs. It does
   not manufacture mappings for older history or rewrite any working branch.
4. Is a no-op when the current state already matches the latest checkpoint.
5. Otherwise appends a private metadata checkpoint after explicit approval. It
   does not create a product commit, an empty private working-branch commit or
   any history rewrite.
6. Refuses ambiguous states and verifies the resulting checkpoint.

If raw Git later creates an unpaired state, the user either adopts the
intentional new state or uses an approved protected recovery operation to return
to a recorded state. DevKit never silently adopts merely to hide drift or
silently reverses a user's direct Git operation. Reflog may aid diagnostics but
is not the durable mapping.

### Selective coordinated operations

For coordinated commits, explicit staging determines affected repositories:

- Product-only staged changes produce product commits only.
- Child-only staged changes produce child commits only; the root gitlink is not
  moved without an explicit integration decision.
- Private-only staged changes produce a private commit only.
- Product and private staged changes produce coordinated commits in the affected
  repositories.
- Unaffected repositories receive no commit.

There is no implicit `add -A`. Product staged changes are required for a product
commit; private staged changes are optional when the operation explicitly
includes only a metadata checkpoint. The same message is used by default for a
linked product/private change, with mapping information kept in private
metadata rather than public commit text. Unstaged tracked modifications in an
affected repository stop the operation.

Prepare commit objects without moving refs where practical, then update refs
only after all required objects exist. Restore earlier refs if a later update
fails. Native Git has no cross-repository atomic transaction, so preflight,
rollback and exact partial-failure reporting are mandatory.

### Reset and uncommit scope

Every destructive reset or uncommit requires an explicit scope:

```text
-Scope product
-Scope devkit
-Scope workspace
```

There is no default scope and no assumption that both repositories reset
together.

Given current product `P5` and private `D4`:

- `-Scope product -To P2` produces `P2 + D4`. Improved private agent content is
  untouched, and the new checkpoint records `P2` with current private `D4`.
- `-Scope devkit -To D2` produces `P5 + D2`; product is untouched.
- `-Scope workspace` restores an exact recorded product/child/private state.

A product-only reset does not require a private reset target. A workspace reset
requires a complete unambiguous checkpoint. Normal branch reset targets must be
ancestors of the current branch HEAD to avoid jumping to unrelated history;
workspace targets must also have valid ancestry for every affected branch.
Missing, duplicate or pre-adoption mappings refuse.

Destructive operations require explicit `-Approve` and `-PreserveLocal`.
`-PreserveLocal` protects the curated local set: `profile/tools/`,
`config.local.json`, `reports/git.log`, and mount link definitions. It never
copies linked dataset contents. `generated/`, `engine/` and `state.json` are
rebuilt. Snapshots live in ignored `.devkit/backups/sync-<id>/`; links are
preserved as links, and restored file hashes and link targets are verified.
Tracked private files are protected by choosing `product` scope, not by
`-PreserveLocal`. Uncommitted tracked changes stop preflight. Broad
`clean -fdx` remains refused.

### Merge, cherry-pick, rebase and remotes

Merge and cherry-pick use checkpoint affected-repository information. A
product-only change has no artificial private change to replay; a private-only
change has no artificial product change to replay. Combined changes define the
corresponding affected scopes. Missing or ambiguous linkage refuses.

Coordinated merge and cherry-pick fail closed on conflict: stop and restore both
sides to the verified pre-operation state where possible. Never auto-resolve
unrelated conflicts or leave one side committed while the other is conflicted.
A later `sync continue` workflow is separate.

Coordinated rebase is refused initially and requires a dedicated later design
for commit remapping, conflict recovery and history-rewrite safety.

Coordinated fetch/push/pull is approved for a later phase with separately
configured product and private remotes. Display remote names, redacted URLs,
branches and commits before explicit approval. Fetch reports drift without an
implicit merge; pull is fetch plus approved mapped merge behavior; push covers
affected branches and sync metadata with verification in a documented order.
If one push succeeds and another fails, report exact partial publication and
recovery steps. Never force-delete or force-rollback a successful remote update.
Remote privacy remains an owner responsibility.

Any operation without safe mapping or implementation must refuse explicitly.

### Implementation order for later approval

1. Unified inventory schema migration and read-only scan/list/status/verify.
2. Explicit inventory registration and unclassified-file reconciliation.
3. Workspace discovery, checkpoint metadata with inventory digests, `sync
   status` and current-state `sync adopt`.
4. Scoped protected reset/uncommit and class-specific restoration verification.
5. Selective coordinated commits and ref-update recovery.
6. Non-destructive branch creation and switching.
7. Optional tracked tool templates with local overlays.
8. Merge and cherry-pick with conflict recovery.
9. Approved coordinated fetch/push/pull with partial-publication reporting.
10. Rebase and other history rewriting only after a separate safety review.

Submodule pin alignment semantics, metadata concurrency, exact rollback and
operation-specific argument schemas must be specified before the corresponding
implementation phases are approved.

### Phase 4 approved implementation specification

Approved for implementation on 2026-12-18. This specification is documentation
only and is not part of the Phase 4 engine commit.

Command surface:

```powershell
devkit sync -Path <workspace> -SyncAction reset `
  -Scope product|devkit|workspace -To <full-commit-sha> `
  -Approve -PreserveLocal

devkit sync -Path <workspace> -SyncAction uncommit `
  -Scope product|devkit|workspace -To <target> `
  -Approve -PreserveLocal
```

- Scope and target have no defaults. Product/devkit targets are full Git commit
  SHAs; workspace targets are full sync-metadata checkpoint SHAs.
- Missing approval or local preservation prints the plan and exits `3` before
  any write. Usage, mapping and unresolved-target errors remain distinguishable
  from safety refusals.
- `reset` hard-restores tracked content only in the selected scopes. Product
  reset leaves private DevKit HEAD/content untouched; devkit reset leaves
  product and child HEADs untouched; workspace reset restores the exact
  recorded product, configured-child and private state.
- `uncommit` soft-moves only affected branches and leaves former committed
  changes staged for review. It intentionally produces `dirty`, does not run
  setup and does not automatically recommit or claim `paired`.
- Only affected branches move. There is no artificial counterpart commit,
  branch switch, fetch, rebase or `git submodule update`.

Preflight requires clean tracked trees; no in-progress operation; attached
branches and resolved HEADs; locally available target objects; valid ancestry
on every affected branch; exact repository mappings; and complete workspace
checkpoints matching current configuration. Missing, duplicate, pre-adoption
or ambiguous mappings refuse. Target root gitlinks must match recorded child
targets. Product/devkit-only operations refuse if they would leave submodule
pin drift rather than moving children implicitly. Missing objects, detached
HEADs and incompatible pins refuse before mutation.

The required local snapshot is `.devkit/backups/sync-<id>/`, covering
`profile/tools/`, `config.local.json`, `reports/git.log`, and mount and recorded
collected-source link definitions. Files are hash-verified and links are
target-verified. External datasets are never traversed or copied. Backups are
retained and local values are never printed or reported.

Mutation uses an exclusive ignored operation lock and revalidates HEADs before
changes. Workspace order is configured children, product root, private DevKit,
then metadata. Checkpoints record operation, scope, target, parent,
post-operation HEADs, pins and inventory digest. Failure rolls back only refs
and content changed by this operation with expected-old checks where
applicable. Incomplete rollback reports each affected repository and retained
backup without hiding partial state.

After hard reset, restore and verify protected local entries, run `devkit setup`
without repeating real-folder migration, run inventory verification and
ordinary validation, and require the intended clean state before the final
checkpoint. After uncommit, preserve staged changes and write only the audit
checkpoint without running setup.

Regression fixtures cover all scopes; approval/preservation gates; ancestry,
mapping, dirty, detached, in-progress, object and pin refusals; private-content
preservation; staged uncommit results; snapshot hashes and links; dataset
non-enumeration; setup/validation; injected metadata failure and rollback;
concurrent HEAD changes; PowerShell 5.1; and the full suite. Implementation uses
`feat/sync-reset` and one Phase 4 commit excluding plans and permission files.

### Phase 5 implementation specification

Approved for implementation on 2026-12-20. This specification is documentation
only and is not part of the Phase 5 engine commit.

Change attribution: added by DeepSeek V4.1 Flash 1214 Free, provider `opencode`,
model id `deepseek-v4.1-flash-free`. The section was inserted after original
line 906. Its new line range and the shift applied to later sections are recorded
in the document change record at the end of this file.

Command surface:

```powershell
devkit sync -Path <workspace> -SyncAction commit -Message <message> -Approve
```

- `commit` is added to the sync action set. `-Message` is required and must be
  non-empty. The same message is used for every affected repository.
- Staging, not a scope argument, selects affected repositories. There is no
  `-Scope` and no `-PreserveLocal`; the operation creates no snapshot and does
  not reset worktrees.
- Without `-Approve`, DevKit prints a read-only plan and exits `3` before any
  write.
- Commit objects are created with `git commit-tree`. Client-side commit hooks,
  signing hooks and project binaries are never executed.

Affected repositories are selected only by staged tracked changes:

- Product staged changes produce a product commit.
- Child staged changes produce child commits only. The root gitlink is not moved.
- Private `.devkit` staged changes produce a private commit only.
- Product and private staged changes produce coordinated commits with the same
  message. Unaffected repositories receive no commit.
- A child-only commit may leave the root gitlink at the previous child commit.
  The operation reports the resulting pin drift; it never moves the pin. Resolve
  reported drift through an explicit owner decision before another coordinated
  commit.
- Staged gitlink changes for configured children are refused until a separate
  approved pin-alignment phase. A staged tree equal to the parent tree is an
  empty commit and refuses.

Preflight requires an existing checkpoint; no merge, rebase, cherry-pick or
revert in progress; attached branches and resolved HEADs; unique repository
identities; no existing pin drift; no unstaged tracked changes in an affected
repository; a resolvable author/committer identity; and at least one non-empty
staged change. Unaffected dirty repositories do not block the commit, but the
resulting metadata state is reported as `dirty`.

The read-only plan prints the action, message, affected repository ids,
branches, current HEADs, staged tree ids, metadata intent and expected state.
Missing approval exits `3` with a request to rerun with `-Approve`.

Apply order:

1. Acquire `.devkit/sync/operation.lock`.
2. Recompute the plan and verify metadata, HEADs, branches, mappings, pins and
   staged tree ids are unchanged. A change exits `4` with no files changed.
3. Run setup without real-folder migration, inventory verification and ordinary
   validation after staging and before creating commit objects. If they change
   tracked files, stop before any commit and ask the user to stage or revert
   them.
4. Save each affected repository index under transient
   `.devkit/sync/commit-<id>/`, write its tree and create its commit object with
   the shared message.
5. Update refs with expected-old checks in configured-child, product, private
   order.
6. Synchronize each affected index and worktree to the new commit.
7. Append a schema 1 metadata checkpoint with `operation=commit`, empty `scope`
   and `target`, and a `commits` array recording `id`, `previous` and `head` for
   each affected repository. The commit message is not stored in metadata.
8. Run inventory verification and ordinary validation again; verify the expected
   state; print each repository's old and new HEAD, the metadata commit and the
   state.

Failure after a ref update reverses updated refs with expected-new checks,
restores saved indexes and tracked worktree content, reverts a newly written
metadata ref with compare-and-swap, and exits `4` with exact partial state.
Incomplete rollback names each repository, whether its ref and index were
restored, the metadata state and retained index backups under
`.devkit/backups/sync-commit-<id>/`. Successful or completely rolled-back
operations remove transient commit backups.

Setup uses a new `-NoToolMigration` switch that skips real-folder migration
without refusing, because a coordinated commit must not repeat migration merely
because tracked inputs changed. Reset keeps its existing `-SkipToolMigration`
refusal for real tool directories.

Regression fixtures cover the approval plan; product-only, private-only,
product+private and child-only commits; no, unstaged and empty staged changes;
detached, in-progress, duplicate-id, missing-checkpoint, existing-pin-drift and
staged-gitlink refusals; shared message use; no executed hooks; ref-update
failure injection; metadata-write failure; setup/validation failure; concurrent
HEAD, mapping, metadata and staged-tree changes; PowerShell 5.1; the full suite;
and package extraction.

Documentation updates cover `CHANGELOG.md`, CLI help, `docs/COMMANDS.md`,
`docs/ARCHITECTURE.md`, `docs/TROUBLESHOOTING.md`, `README.md`,
`docs/README.md`, `tests/README.md` and
`templates/agents/project-devkit/sync.md`. `project-devkit` remains private-only;
coordinated commits are a product-owner workflow.

Implementation uses `feat/sync-commit`, stacked on Phase 4 commit `d8dca19`,
and one Phase 5 commit excluding this plan and permission files. No push, tag or
version change.

### Consolidated phase implementation specifications

This section gives implementation-level guidance for every phase so a smaller
model can execute one phase without inventing behavior. Phase 4 and Phase 5
above remain authoritative; their entries here only point to those sections.
Phases 1-3 are implemented and must be preserved. Phases 6-10 are proposed and
require explicit owner approval before implementation. Change attribution and
line ranges are in the document change record at the end of this file.

#### Phase 1 - Unified private-data inventory (implemented in 97ad3bd)

Status: implemented in commit `97ad3bd`. Authoritative code is
`src/Lib/Inventory.ps1` and `src/Commands/Invoke-DevKitInventory.ps1`; tests are
in `tests/cases/05-private.ps1`, `tests/cases/02-core.ps1` and
`tests/cases/09-static.ps1`; user documentation is `docs/INVENTORY.md` and
`docs/COMMANDS.md`.

Command surface:

```powershell
devkit inventory -Path <project> -InventoryAction scan
devkit inventory -Path <project> -InventoryAction list
devkit inventory -Path <project> -InventoryAction status
devkit inventory -Path <project> -InventoryAction verify
```

Required behavior:

- The manifest is `.devkit/private/manifest.json` with schema 3 and an
  `inventory` array. It lives in the independent private `.devkit` repository.
- `scan` rebuilds the live inventory and writes the manifest. It does not stage
  or commit. `list` prints recorded entries. `status` compares recorded and live
  state without writing. `verify` validates schema, lifecycle entries, hashes,
  links and tracking classes and exits `2` on failure.
- Entries cover ordinary private tracked inputs and metadata for generated,
  runtime, local-overlay, backup, mount, audit and other local-only files.
  Classes include `devkit-tracked`, `devkit-ignored`, `product-excluded`,
  `product-tracked-violation`, `external-link` and `unclassified`.
- External datasets contribute mount entries only; never follow, enumerate or
  hash external link contents. Secret values are never recorded.
- Exclude the real `.devkit/sync` directory from scans and force the
  `.devkit/private/manifest.json` self-size to `0` so the digest is stable.
- `init` creates the manifest, `setup` refreshes it, and `private collect`
  updates lifecycle and inventory entries.

Refusals and invariants:

- Refuse unsafe paths, secret containers, product-tracked private candidates
  and invalid schemas with exit `4` for safety or `2` for verification.
- Never commit, collect, move or delete files during `scan`, `list`, `status`
  or `verify`.
- Never read `.env`, credential stores or restricted uploads into output.

#### Phase 2 - Explicit inventory registration (implemented in 0b72500)

Status: implemented in commit `0b72500`. Authoritative code is
`New-DevKitInventoryRegistration` in `src/Lib/Inventory.ps1`; tests are in
`tests/cases/05-private.ps1`.

Command surface:

```powershell
devkit inventory -Path <project> -InventoryAction register `
  -InventoryPath <project-relative-path> `
  -InventoryTracking devkit-tracked|devkit-ignored|product-excluded|external-link
```

`devkit-git` is accepted as an alias for `devkit-tracked`; `local-only` is
accepted as an alias for `devkit-ignored`.

Required behavior:

- Resolve the path inside the project. Refuse absolute paths, paths outside the
  project, `..` traversal, missing paths, empty directories, secret names and
  product-tracked private candidates with exit `4`.
- Support files, directories, file links and directory links. Never follow a
  link to enumerate or copy its target.
- `devkit-tracked` records a private source for a later commit;
  `devkit-ignored` adds a DevKit ignore rule; `product-excluded` adds a local
  product exclude; `external-link` records only the link definition.
- Update only the private manifest. Do not stage, commit, copy, move or delete
  project content. Registration and commit remain separate approved operations.

#### Phase 3 - Workspace status and adoption (implemented in 332860f)

Status: implemented in commit `332860f`. Authoritative code is `src/Lib/Sync.ps1`
and the workspace helpers; tests are in `tests/cases/10-sync.ps1`; user
documentation is in `docs/COMMANDS.md`.

Command surface:

```powershell
devkit sync -Path <project> -SyncAction status
devkit sync -Path <project> -SyncAction adopt -Approve
```

Required behavior:

- Discover the product root, configured child repositories or submodules and the
  independent private `.devkit` repository. Repository IDs are `product`,
  `devkit` and configured child IDs; paths are project-relative.
- `status` is read-only and reports the latest checkpoint or `none`, each
  repository's ID, kind, branch, HEAD and path, staged and unstaged tracked
  state, in-progress operations, submodule pins, the recorded schema 3 inventory
  digest, live inventory differences and one workspace state with a hint.
- States are `paired`, `unpaired`, `external-change`, `dirty`,
  `operation-in-progress`, `ambiguous` and `pin-drift`.
- `adopt` requires clean staged and unstaged tracked trees, no merge, rebase,
  cherry-pick or revert, unique repository IDs, attached branches and resolved
  HEADs, and no submodule pin drift. An already paired adoption is a no-op.
- A non-paired adoption requires `-Approve` and appends one schema 1
  `checkpoint.json` commit to `refs/devkit-sync/state` in `.devkit`. Metadata is
  built with a unique temporary file and alternate index under the ignored
  `.devkit/sync/` directory. A compare-and-swap ref update refuses concurrent
  replacement.
- The checkpoint records `schema`, `operation`, `scope`, `target`, `adoptedAt`,
  `parent`, product branch and HEAD, each repository ID, branch, HEAD and pin,
  private branch and HEAD, and the inventory manifest path and SHA-256.
- Exit `3` when approval is required, `4` for unsafe states, `1` for config,
  unresolved HEAD or usage errors, and `5` when Git is unavailable.

Invariants:

- Never create product or private working-branch commits, move branches or pins,
  rewrite history, run setup, contact remotes or change agent definitions.
- A direct Git change is reported as `external-change`; never reverse it
  silently.
- Live inventory differences remain visible even when the recorded state is
  `paired`.

#### Phase 4 - Scoped reset and uncommit (implemented in d8dca19)

Status: implemented in commit `d8dca19`. The authoritative specification is
`### Phase 4 approved implementation specification` above; do not reimplement,
widen or weaken it. Regression coverage is `tests/cases/11-sync-reset.ps1` and
the Sync suite. Preserve the approval and preservation gates, snapshot and
collected-link handling, workspace validation, lock revalidation, rollback
reporting and the no-remote/no-pin-move rules.

#### Phase 5 - Selective coordinated commits (approved, not implemented)

Status: approved specification above; implementation has not started. Implement
exactly `### Phase 5 implementation specification`, including the approval
plan, staged-repository selection, commit-tree preparation, ref-update recovery,
`operation=commit` metadata, `-NoToolMigration` setup behavior, tests and the
`feat/sync-commit` commit boundary. Do not add scope defaults, implicit staging,
pin movement, hooks or remote contact.

#### Phase 6 - Branch creation and switching (proposed)

Status: proposed; owner approval is required before implementation.

Goal: create and switch local branches without reset, force, hooks, remote
contact or implicit submodule pin movement.

Proposed command surface:

```powershell
devkit sync -Path <workspace> -SyncAction branch -BranchAction create `
  -Name <branch> -Scope product|devkit|workspace [-From <commit>] -Approve

devkit sync -Path <workspace> -SyncAction branch -BranchAction switch `
  -Name <branch> -Scope product|devkit|workspace -Approve
```

- `-Name` must pass `git check-ref-format --branch` and must not start with `-`.
- `create` uses `git update-ref refs/heads/<name> <from>` with an expected zero
  old value. `-From` defaults to the current HEAD and must be a full local
  40-character commit id. It creates only a local branch and does not change the
  current branch, index or worktree.
- `switch` requires the branch to exist locally. It changes HEAD with
  `git symbolic-ref HEAD refs/heads/<name>` and updates the index and worktree
  with `git read-tree --reset -u <name>`. This avoids client-side checkout hooks;
  the engine never executes project binaries.
- Scope order for `workspace` is configured children, product, then private
  `.devkit`. `product` and `devkit` affect only that repository.
- `switch` appends `operation=branch`, the scope and `target=<branch>` metadata
  after all switches succeed and reports the resulting state. `create` writes no
  metadata because it does not change the current workspace state.

Preflight refuses dirty tracked worktrees, in-progress operations, detached or
unresolved HEADs, duplicate IDs, existing pin drift, a missing or existing
branch as appropriate, and invalid names. On a partial switch failure, restore
the previous symbolic ref and tree in reverse order, leave metadata unchanged
and report exact partial state.

Tests must cover create and switch for all scopes, existing and missing branches,
invalid names, dirty, detached, in-progress, pin drift, partial switch rollback,
metadata, no hooks, PowerShell 5.1 and the full suite.

Do not delete branches, create remote-tracking branches, force, reset, move pins,
run hooks or contact remotes in this phase.

#### Phase 7 - Tracked tool templates (implementation decisions recorded 2026-12-23)

Status: implementation decisions recorded 2026-12-23 before editing engine
behavior; implementation has not been committed yet. The approved design intent
is section 12 above; the concrete decisions below are the implementation
contract.

Concrete path and ownership decisions:

- One optional template tree per registered tool id at
  `.devkit/profile/tool-templates/<tool-id>/`; local overrides remain at
  `.devkit/profile/tools/<tool-id>/`. There is no template manifest or schema;
  the tree layout mirrors the local overlay config target, agent directory and
  arbitrary top-level entries, and `skillDirectory` stays reserved.
- Templates are never created, modified, deleted or committed by `init`,
  `setup`, `validate`, `update`, `sync reset` or migration. `init` creates no
  template directory and keeps only `/profile/tools/` ignored. Uncommitted
  changes to tracked templates keep the private worktree dirty and stop
  coordinated operations through the existing clean-worktree preflight.
- Existing reset snapshot roots are unchanged (`profile/tools/`,
  `config.local.json`, `reports/git.log`, `mounts`, collected source links).
  Tracked templates are restored with the rest of the private history by reset,
  while ignored local overlays are captured and restored by `-PreserveLocal`.
- Portable `devkit update` runs the new engine's normal setup, so it resolves
  and validates existing templates without copying or tracking them.
- Engine templates, `$schema`, config schema and `Get-DevKitGeneratedHash` are
  unchanged. Generated validation compares regenerated config, agents and
  entries against current engine, template and local sources.

Resolution decisions:

- Tool resolution exposes both `TemplatePath` and `OverlayPath`. Every setup
  (including `-DryRun`), validation and migration path that resolves tools
  validates template trees first.
- OpenCode config is layered engine template, then template config, then local
  overlay config. Non-permission properties from each present layer override
  earlier values. The permissions array comes from the most specific layer
  that supplies a `permissions` property (local, then template, then engine);
  engine rules and private-data rules are appended when missing, exact
  `action`/`resource`/`effect` duplicates collapse, and `default_agent` is
  forced to `project-devkit` after layering. Arrays are never unioned across
  layers.
- Copy-adapter config uses the local overlay config verbatim when present,
  otherwise the template config verbatim, otherwise the engine template.
- Template agents are additive after canonical generated agents and neutral
  OpenCode-only profile agents, and before local overlay agents. New ids are
  added; byte-identical duplicates collapse; different content against an
  existing canonical, neutral or template id stops setup with exit `4`.
  Local overlay agents use the same rule and therefore cannot silently replace
  a template definition. Neutral agents stay OpenCode-only and tool templates
  never cross tool ids.
- Template arbitrary top-level entries are consumed before local overlay
  entries. A local entry with the same name and identical kind/content collapses
  to the template source; a same-name entry with different kind or content
  stops setup with exit `4`. Disabled tools do not consume templates.

Template validation decisions:

- Template validation refuses with exit `4` (and validation command failure)
  any unknown entry directly under `.devkit/profile/tool-templates/` whose name
  is not a registered tool id, including disabled tool ids that are not in the
  registry.
- Walking every template tree refuses link targets that are absolute or contain
  `..`, links that resolve outside the project root, and links that resolve
  into reserved managed paths: `.devkit/generated`, `.devkit/engine`,
  `.devkit/backups`, `.devkit/mounts`, `.devkit/sync`, `.devkit/reports`,
  `.devkit/state.json` and `.devkit/config.local.json`.
- Template file and directory names are checked with
  `Get-DevKitPrivateSensitiveReason`; secret-like names are refused.
- Template file content is scanned textually and JSON values structurally.
  Refused content includes private-key blocks, known provider token formats
  (AWS access keys, GitHub, Slack, OpenAI/Anthropic `sk-`, Google, Stripe),
  Bearer and JWT tokens, and sensitive key/value assignments with a
  non-placeholder value. Placeholder/env-reference forms such as `$NAME`,
  `${NAME}`, `{{...}}`, `<...>`, `your-*`, `example*`, `changeme`, `redacted`
  and `xxxx*` are allowed.
- Content refuses absolute filesystem paths (Windows drive-rooted, UNC rooted,
  segment-bearing POSIX rooted paths in text and any leading `/` or `~` path in
  JSON string values) and `..` path traversal segments. Normal relative paths
  and permission glob patterns remain valid.
- Setup writes only the existing generated output and root-link locations.
  Reserved managed paths are never template write targets, and the template
  tree is never a generation target. Promoting an overlay into a template stays
  a manual reviewed copy with no automatic export.

Concrete test decisions:

- New `tests/cases/14-tool-templates.ps1` registered as the `Templates` suite
  (and in `All`) covers template-over-engine and local-over-template precedence,
  permission selection/addition/deduplication, forced `default_agent`,
  copy-adapter verbatim precedence, additive/collapsing/conflicting template
  and local agents, arbitrary template entries with local collapse/conflict,
  disabled-tool behavior, secret name/content refusals, absolute/`..`/escaping
  link/unknown-tool/reserved-path refusals, init/setup/update behavior,
  neutral-skill non-duplication, tracking/ignore behavior, local overlay
  preservation during sync reset with template restoration, and Windows
  PowerShell 5.1 plus the full suite. Documentation updates cover
  `docs/CONFIGURATION.md`, `docs/COMMANDS.md`, `docs/ARCHITECTURE.md`,
  `docs/INVENTORY.md` and `CHANGELOG.md`, with static assertions for the
  contract vocabulary.

#### Phase 8 - Merge and cherry-pick (proposed)

Status: proposed; the exact command schema requires owner approval before
implementation.

Goal: coordinated merge or cherry-pick with fail-closed conflict recovery.

Proposed command surface:

```powershell
devkit sync -Path <workspace> -SyncAction merge -Scope product `
  -ProductCommit <sha> -Approve

devkit sync -Path <workspace> -SyncAction merge -Scope devkit `
  -DevkitCommit <sha> -Approve

devkit sync -Path <workspace> -SyncAction merge -Scope workspace `
  -ProductCommit <sha> -DevkitCommit <sha> `
  [-ChildCommit <id>=<sha>] -Approve

devkit sync -Path <workspace> -SyncAction cherry-pick -Scope product `
  -ProductCommit <sha> -Approve

devkit sync -Path <workspace> -SyncAction cherry-pick -Scope devkit `
  -DevkitCommit <sha> -Approve

devkit sync -Path <workspace> -SyncAction cherry-pick -Scope workspace `
  -ProductCommit <sha> -DevkitCommit <sha> `
  [-ChildCommit <id>=<sha>] -Approve
```

- Scope is explicit and must match the affected repositories recorded by the
  latest checkpoint. Missing or ambiguous linkage refuses. A product-only change
  has no private counterpart; a private-only change has no product counterpart.
- Every supplied commit must resolve locally and be an ancestor or explicitly
  allowed source for the affected repository. Preflight requires clean tracked
  worktrees, no in-progress operation, attached branches, resolved HEADs, unique
  IDs, no pin drift and an existing checkpoint.
- Apply in configured-child, product, private order. On any conflict, stop,
  abort the in-progress merge or cherry-pick in every affected repository and
  restore all affected refs, indexes and worktrees to the verified pre-operation
  state. Never leave one side committed while another is conflicted and never
  auto-resolve unrelated conflicts.
- After all affected operations succeed, append `operation=merge` or
  `operation=cherry-pick`, the scope and target metadata and verify the state.
  A later `sync continue` workflow is separate and is not part of this phase.
- Incomplete recovery names each repository, its ref/index/worktree state, the
  metadata state and any retained backup.

Tests must cover product-only, private-only and combined operations, conflict
aborts, missing or ambiguous linkage, dirty and in-progress refusals, partial
failure recovery, no auto-resolution, PowerShell 5.1 and the full suite.

Do not rewrite history, contact remotes, move pins, run hooks or leave a
partially committed workspace.

#### Phase 9 - Coordinated fetch, pull and push (implemented in 1f6d1ec)

Status: implemented on `feat/sync-branch` in commit `1f6d1ec` (2026-12-27) with
full-suite, Static, All and Windows PowerShell 5.1 evidence in the commit
message. The consolidated specification below remains the record of the
approved contract that was implemented. Remote
privacy and credentials remain owner responsibilities.

Proposed command surface:

```powershell
devkit sync -Path <workspace> -SyncAction fetch -Scope product|devkit|workspace `
  -Remote <name> -Approve

devkit sync -Path <workspace> -SyncAction pull -Scope product|devkit|workspace `
  -Remote <name> -Branch <branch> -Approve

devkit sync -Path <workspace> -SyncAction push -Scope product|devkit|workspace `
  -Remote <name> -Branch <branch> -Approve
```

- A remote must be explicitly named; there is no implicit default and no
  credential storage. For workspace scope, require one remote per affected
  repository rather than assuming a shared remote; the exact per-repository
  flags require owner approval.
- Before approval, print remote names, redacted URLs, branches and commits.
  Never print user information, tokens or credentials.
- `fetch` updates remote-tracking refs only and reports drift. It never merges.
- `pull` is fetch plus the approved Phase 8 mapped merge; it never merges
  implicitly and requires `-Approve`.
- `push` updates affected working branches and the private metadata ref in a
  documented order: configured children, product, private branch, then
  `refs/devkit-sync/state`. Verify each update. Never force, force-delete or
  force-rollback a successful remote update.
- On partial publication, report exactly which remote refs succeeded, which
  failed and the recovery steps. Remote updates cannot be rolled back by DevKit.

Preflight refuses missing remotes, missing branches, dirty worktrees,
in-progress operations, detached HEADs, pin drift, missing approval and any
request that would require force. Tests must use disposable local bare remotes
and cover fetch drift, approved pull, push order, partial push failure,
redaction, no implicit merge, no force, PowerShell 5.1 and the full suite.

Do not store credentials, print secrets, force, auto-merge on fetch or publish
metadata before working branches.

#### Phase 10 - Rebase and history rewriting (implemented in 10b9a62)

Status: implemented on `feat/sync-branch` in commit `10b9a62` (2026-12-28).
Approval chain: the draft specification below was prepared 2026-12-27, the
owner reviewed and approved implementation ("do it") with the safety gates it
defines, and the implemented `rebase` action carries those gates: plan plus
`-Approve` plus `-ConfirmHistoryRewrite`, the `DEVKIT_UNATTENDED` prohibition,
backup refs, all-or-nothing rollback with the checkpoint unchanged on any
failure, and no publishing or force. The earlier refusal requirement applied
to the unimplemented window and is superseded by the gated action; every
non-rebase action still refuses history rewriting.

A future rebase or history-rewrite design must define commit remapping, conflict
recovery, backup refs, force-with-lease policy, metadata rewrite, approval gates,
autonomous-mode prohibition, partial-failure reporting and disposable tests.
Until then, any `rebase` or history-rewrite action must refuse with exit `4` and
a message that history rewriting is not approved, and must change no refs,
indexes, worktrees or metadata. Tests assert the refusal and unchanged state.

### Phase 10 draft specification (PROPOSED - NOT APPROVED)

Status: draft prepared 2026-12-27 for the owner safety review required above.
Nothing here is approved or implemented; engine behavior is unchanged and
`rebase` and history rewriting continue to refuse with exit `4` until the owner
approves a final specification. Every topic the blocked entry requires is
addressed below; the owner may amend or reject any decision.

Proposed surface. Two new approved actions with the same plan/show/approve
shape as merge: `devkit sync -SyncAction rebase -Scope product|devkit|workspace
-RebaseOnto <commit-or-branch>` replays each affected branch onto a new base,
and `-SyncAction reword -Message` rewrites commit messages only. Message
rewriting reuses the rebase machinery with `--onto` fixed at the current base;
implementation may land as separate approved increments. Both reject remote
options and never contact remotes. Implementation record 2026-12-28: this
increment implements `rebase` only; `reword` remains a separate future
approved increment.

Commit remapping. Rebase runs per repository through `Invoke-DevKitScopedGit`
as `git rebase --onto <newBase> <oldBase> <branch>` with hooks disabled and
prompts off, exactly like every sync operation. DevKit computes `oldBase` as
the merge-base of the branch and the requested target and never rewrites
commits outside that range. The plan records the range and expected commit
count per repository; a count mismatch at apply time aborts before any ref
moves. DevKit never edits commit content, authors, submodule pins or trailers;
replayed commits carry exactly what Git replays.

Backup refs. Before the first ref moves, DevKit writes
`refs/devkit-sync/backup/rebase-<operationId>/<repoId>` at each original
branch head and retains the existing `.devkit/backups/sync-rebase-<operationId>/`
snapshot. Backup refs are deleted only after full success and verification.
On any failure they remain and are printed with the exact manual recovery
commands.

Force-with-lease policy. Phase 10 v1 never publishes: after an approved
rebase, push remains refused and rewritten history is published only by a
separate approved push, which must then use
`--force-with-lease=<remoteRef>:<expectedOld>` where `expectedOld` is the
remote-tracking commit from the last `devkit sync fetch`. A missing or stale
tracking ref refuses with exit `4` ("fetch first"); plain `--force`,
`--force-if-includes` and lease bypasses are refused by argument validation
before any Git call. Publishing rewritten history is its own approved
operation with its own partial-publication report; it is never combined with
the rebase that created it.

Conflict recovery. Rebase stops on the first conflict. DevKit performs the
same all-or-nothing rollback as merge: original branch refs, indexes and
worktrees restored, metadata unchanged, backup retained, exit `4` with
per-repository `restored` status. There is no `--continue`, `--skip` or
automatic resolution, ever. The owner reruns after resolving manually or
chooses a different target.

Metadata rewrite. Only after every repository rebases and verifies clean does
DevKit write a new `refs/devkit-sync/state` through the existing
compare-and-swap metadata commit path, recording `operation=rebase` with the
old-to-new head mapping and requiring workspace state `paired` before and
after, exactly like merge. If metadata creation fails, local branches stay
rebased, the failure is reported with backup refs, and recovery is a separate
owner-approved operation - the asymmetry is reported explicitly, never hidden.
Submodule pins move only as part of replayed commit content; DevKit never
edits a pin directly, and pin drift still refuses before the operation.

Approval gates. Without `-Approve` the command prints the plan (per-repository
old base, new base, replay range, commit count, backup ref names) and exits
`3`. Because history rewriting is destructive in a way merge is not, both
actions additionally require an explicit `-ConfirmHistoryRewrite` flag;
without it the approval is refused with an explanatory message. The plan is
revalidated under the operation lock immediately before applying, and the
lock is held across rebase and metadata write.

Autonomous-mode prohibition. Rebase and reword refuse with exit `4` whenever
they run without an interactive owner decision path: when triggered from an
unattended automation, scheduled task or non-interactive stdin. The engine
refuses the operation before planning, and the refusal itself changes
nothing. This is enforced in addition to `-Approve` and
`-ConfirmHistoryRewrite`, not instead of them. Implementation record
2026-12-28: probing this environment showed stdin is always redirected for
agent and automation hosts, so a stdin check would refuse every invocation
including interactive owner use. The implemented contract is an explicit
`DEVKIT_UNATTENDED` environment marker that automation runtimes and scheduled
tasks set; the engine refuses before planning when it is present.

Partial-failure reporting. Local rebase steps are rollable back, unlike
remote pushes. On first failure DevKit stops, rolls back every touched
repository, and reports exactly: rebased (rolled back), failed (with
sanitized Git output), not attempted, retained backup refs and recovery
steps. Metadata is written only after complete success, so a failed rebase
leaves `refs/devkit-sync/state` and every working ref exactly as before.
Implementation record 2026-12-28: the metadata-failure asymmetry sketched
earlier in this draft (keeping rebased branches when only the metadata write
fails) was dropped as inconsistent with this guarantee; the implemented
behavior rolls every touched repository back on any failure, including a
metadata update failure, which is the stronger all-or-nothing contract and
matches the merge recovery rules.

Disposable tests. Only after approval: `tests/cases/17-sync-rebase.ps1` with
local fixtures, covering the exit-4 refusal for every existing operation
(kept from today), plan and approval gate, clean rebase that re-pairs state,
conflict rollback leaving refs and metadata unchanged, replay-count mismatch
abort, missing `-ConfirmHistoryRewrite`, metadata compare-and-swap failure,
and lease refusals for the separate publish path, under PowerShell 7 and
Windows PowerShell 5.1.

## 12. Design topic B - shareable tool configuration templates

The owner approved optional tool-configuration tracking with two explicit
layers in principle:

```text
.devkit/profile/tool-templates/<tool-id>/   # reviewed tracked defaults
.devkit/profile/tools/<tool-id>/            # ignored local overrides
```

The purpose is to save setup time on a new system while retaining the local
privacy boundary. Tracked templates participate in paired private history and
may be restored to an earlier state by a coordinated reset. Local overlays stay
ignored and are protected by the required `-PreserveLocal` snapshot/restore
path. Uncommitted tracked-template changes make the worktree dirty and stop the
operation rather than being silently discarded. The exact path, schema and
merge semantics remain undecided.

Approved content and agent decisions on 2026-12-15:

- Support the current overlay content classes: tool-scoped agents, tool config
  and reviewed arbitrary entries such as `command/` and `plugins/`.
- Keep tracked skills in neutral `profile/skills/`; do not duplicate them into
  tool templates.
- Template agents are additive-only initially. New IDs are allowed, identical
  duplicates collapse, and different content for an existing canonical, neutral
  or earlier template ID stops setup. Local overlays cannot silently replace a
  different template definition. Engine-owned agent overrides require a later
  explicit design. Neutral profile agents remain OpenCode-only.

Approved configuration semantics on 2026-12-15:

- Resolution is engine defaults, then the tracked template, then the local
  overlay, then DevKit-managed safety rules.
- For OpenCode ordinary non-permission properties, template values override
  engine defaults and local values override template values.
- For OpenCode permissions, use the most specific array supplied: local overlay
  when present, otherwise template, otherwise engine. Add missing engine-managed
  and private-data rules, deduplicate exact matches, and force `default_agent`
  to `project-devkit`. Do not blindly union contradictory arrays.
- Copy-adapter config uses the tracked template verbatim when present; an
  explicit local overlay config takes verbatim precedence; otherwise use the
  engine template.
- Arbitrary template entries are consumed first. Identical local duplicates
  collapse and different content for the same name stops setup.
- Initial templates are team defaults only, one reviewed template per tool.
  Personal preferences stay in the local overlay; named personal profiles are
  deferred.
- Promoting an existing overlay into a tracked template is a manual reviewed
  copy step, never an automatic export that could capture secrets, private paths
  or machine-specific settings.

Design constraints:

- Keep local overlays ignored.
- Make template consumption explicit and reproducible.
- Keep agent variants tool-scoped; do not infer cross-tool compatibility.
- Keep enabled overlay skills shared and conflicting content refused.
- Never unignore generated, engine, backup, mount or audit-state directories to
  solve configuration portability.
- Add disposable tests before changing behavior.

The implementation specification must still define the final template path,
validation for absolute paths and sensitive content, migration/init/update
behavior, and exact tests for the approved merge and conflict rules.

## 13. New-session startup checklist

1. Read this file, `plan/004-agent-context-structural-phase.md`, `plan/README.md`
  and the core-maintainer instructions.
2. Inspect the actual repository with explicit `git -C` commands. Do not assume
  the working tree or installed runtime matches this document.
3. Expected baseline at capture is `c33afcc`; confirm the current HEAD and any
  later owner-approved commits before editing.
4. At capture, two unrelated working-tree items were deliberately excluded from
  all phase commits and must not be silently incorporated or deleted:
   - Modified `.opencode/agents/core-maintainer.md` adding broader `pwsh *src/*`
     and `pwsh *build/*` shell permissions.
   - Untracked `plan/Two-Model Architect–Engineer Agent Architecture.md`.
  Resolve these only with the owner.
5. Use the approved `devkit sync` and `-PreserveLocal` directions in sections 11
  and 12, but finish the detailed operation and template-merge semantics before
  implementing. The example template path is not yet an engine contract.
6. When the detailed design and a phase are approved for implementation, record
  the concrete decisions and phase boundaries in this plan before editing
  engine behavior.
7. For each implementation phase, add regression tests in disposable fixtures,
  run affected suites while iterating, and run the full suite before commit:

   ```powershell
   pwsh -NoProfile -ExecutionPolicy Bypass -File tests\Test-DevKitCore.ps1 -Suite Static
   pwsh -NoProfile -ExecutionPolicy Bypass -File tests\Test-DevKitCore.ps1 -Suite All
   ```

  Add Windows PowerShell 5.1 runs for compatibility changes or release
  verification. Commit with `Tests:` and `Verification:` evidence only after
  explicit owner approval.
8. Before release readiness, rebuild `build/devkit-0.4.0.rms` without changing
  the version, reinstall it, smoke-test a fresh project and rerun both agent
  discovery commands. The owner alone tags, pushes or publishes.

## 14. Initial specifications saved for review, not implementation approval

The owner requested that these specifications be saved while further questions
remain open. They are not approval to implement. The dual-mode workspace-state
model supersedes the earlier empty-private-anchor-commit proposal.

### Prerequisite inventory phase

Before `sync status` and `sync adopt` rely on compatible workspace checkpoints,
implement the unified inventory described in section 7B:

- Migrate the existing collected manifest without data loss.
- Implement read-only inventory scan/list/status/verify for ordinary tracked,
  local-only, generated, runtime, backup, audit, collected and mount entries.
- Implement explicit registration and unclassified-file reconciliation without
  auto-staging or assuming that every untracked file is private.
- Prove that existing private collect/verify/prune/restore behavior remains
  compatible and that mount contents and secret values are never read or copied.

Only after those foundations pass their tests should the following sync adoption
phase begin.

### Proposed command surface

```powershell
devkit sync -Path <workspace> -SyncAction status
devkit sync -Path <workspace> -SyncAction adopt -Approve
```

The sync adoption phase changes no product or private working-branch history.
Its only Git-history write is an approved append-only private metadata
checkpoint. Inventory registration is a separate explicit workflow.

### Proposed `status` behavior

Discover the product root, configured product child repositories and independent
`.devkit` repository without treating `.devkit` as a submodule. Report:

- Each repository ID, relative path, branch and HEAD SHA.
- Tracked staged/unstaged state and any merge/rebase/cherry-pick in progress.
- Root gitlink expectations and actual child HEADs where applicable.
- Latest compatible workspace checkpoint and unified-inventory digest, if any.
- Inventory missing, new-unregistered, drift, wrong-class, product-violation and
  unclassified states discovered by the current scan.
- State as `paired`, `unpaired`, `external-change`, `dirty`,
  `operation-in-progress`, `ambiguous` or pin drift.
- Recovery hints for direct Git changes without printing private file contents
  or credentials.

`status` changes nothing. Exact output formatting and exit-code mapping still
require review.

### Proposed `adopt` behavior

1. Require clean tracked trees in every repository included in the checkpoint;
   ignored local files are allowed and are represented only through their
   inventory metadata, not committed content.
2. Require no Git operation in progress.
3. Resolve current product, child and private HEADs and root gitlink expectations.
4. If the state already matches the latest checkpoint, report it and write
   nothing.
5. Otherwise append a private metadata checkpoint with the unified-inventory
   digest after `-Approve`. Do not create a product commit, private working-
   branch commit, empty counterpart or history rewrite.
6. Refuse ambiguous mappings and verify that status subsequently reports the new
   checkpoint.

Earlier history remains unadopted. Direct Git operations are reconciled only by
an explicit later adoption or protected recovery decision.

### Proposed regression fixtures

- Fresh adoption and already-paired idempotence.
- Adoption requires `-Approve`.
- No product or private working-branch HEAD changes.
- Metadata contains the current full workspace state and no public metadata.
- Dirty product, child or private tracked trees stop before changes.
- In-progress Git operations stop.
- Unrelated histories work because adoption anchors current state only.
- Direct product, child and private changes are detected for later adoption.
- Missing and duplicate mappings produce clear errors.
- Unborn or unusual HEAD states fail with actionable text.
- Local overlays remain untouched.
- Root/child pin drift is reported without automatic child movement.
- Full suite before any implementation-phase commit, with `Tests:` and
  `Verification:` evidence.

Later phase specifications must preserve the approved decisions for selective
coordinated commits, branch operations, tracked tool templates, scoped protected
reset, conflict stop/restore, approved remote coordination and deferred rebase.

## 15. Open discussion before implementation

The dual-mode model and checkpoint storage are approved in principle. Remaining
discussion includes:

- Exact sync metadata schema, concurrency and push/fetch behavior.
- Final unified-inventory schema, migration mapping, volatile-hash policy and
  reconciliation performance for large local trees.
- Rollback when working refs move but metadata creation fails.
- Submodule pin alignment and child checkout approval rules.
- Exact command arguments and output for each later operation.

Arbitrary user-file registration is settled: use `private collect` plus its
manifest, with no new `privateData.files[]` schema.

Resolve and record answers here, then request explicit approval for the first
implementation phase. Until that approval, the correct implementation action is
**none**.

## 16. Required implementation safeguards and agent/documentation updates

These requirements must be satisfied before the corresponding sync feature is
reported as release-ready.

### Runtime compatibility and link preservation

- `sync status` and `sync adopt` must not run init, recreate `.devkit`, clear
  generated state, retarget root links or change product/private working-branch
  history.
- Scoped destructive operations require approval, explicit scope, clean
  preflight, protected backups and verified restoration. Broad `clean -fdx`
  remains refused.
- After any coordinated operation that changes tracked inputs, run `devkit setup`
  and `devkit validate` so generated definitions, configs, skills and copy
  fallbacks are refreshed. Do not repeat real-folder migration merely because
  tracked inputs changed.
- Add regression coverage for existing init/setup/validate/update behavior,
  root instruction/tool links, definition and skills copy fallbacks, profile
  overlays and staged migration. The existing full suite must pass before each
  phase commit, followed by package rebuild/install and fresh-project smoke
  verification for the final feature.

### Agent vocabulary and autonomous-mode safety

Before shipping sync behavior, update `templates/AGENTS.core.md`, both
`templates/agents/project-devkit/AGENT*` variants and the appropriate product
agent guidance. Keep always-loaded prompts lean and put detailed sync procedures
in a new routed task-context file such as
`templates/agents/project-devkit/sync.md`, with a product-owner equivalent where
required.

Agent guidance must distinguish:

- `project-devkit`: private data and private Git only.
- Product owner/`project-coder`: authorized product and coordinated workspace
  operations.
- Human owner: required for destructive, remote, credential and
  submodule-sensitive operations.

Provide machine-readable status/reason codes for `paired`, `unpaired`,
`external-change`, `dirty`, `operation-in-progress`, `ambiguous` and pin drift so
agents do not guess. Autonomous mode never bypasses approval for hard reset,
clean, rebase/history rewrite, remote publication, credentials, submodule
alignment or ambiguous adoption/conflict resolution. Static tests must enforce
prompt budgets and router completeness; integration tests must cover correct
`status`, `adopt`, scope and `-PreserveLocal` usage. Add recommendation fixtures
for every file in the review list: public content returns `project-git`,
private development content returns `devkit-git`, machine-local content returns
`local-only`, secret/restricted content returns `blocked` without content
exposure, and insufficient evidence returns `unclassified` with no automatic
move or commit.

### Development-document content review and tracking recommendation

Add a routed inventory procedure at `templates/agents/project-devkit/inventory.md`
and route it from both `AGENT.md` and `AGENT.openclaude.md`; keep the detailed
procedure out of the always-loaded prompts. It must instruct the runtime agent
to review content and intended audience before recommending where these files
belong:

```text
PROJECT_SPEC.md
SECURITY.md
PRIVACY.md
ENV.md
ACCOUNT_MANAGER.md
DATABASE_SCHEMA.md
OBSERVABILITY.md
DASHBOARD_SPEC.md
STRUCTURE.md
CONFIGURATION.md
DEVELOPMENT.md
TESTING.md
```

The recommendation result must be one of:

- `project-git`: released/public behavior, public contracts, contributor setup,
  tests or architecture with no sensitive content.
- `devkit-git`: unpublished requirements, internal plans, private architecture,
  local paths, non-public security controls, sensitive schema/infrastructure or
  AI/development workflow details.
- `local-only`: personal or machine-specific configuration, overlays, mounts,
  backups and audit state that should not be committed anywhere.
- `blocked`: credentials, secret values, raw uploads, personal/restricted data
  or content that must not enter prompts, logs, fixtures, model context or Git.
- `unclassified`: insufficient evidence; do not publish and ask the user.

Use deterministic checks first for Git state, known secret names/patterns and
local paths. If semantic content review is needed, inspect only content the user
and tool permissions allow. Never read `.env`, credential stores or restricted
uploads into model context. Do not reproduce private file contents in the
recommendation; use sanitized reason codes and optional file/line references.

The agent presents evidence and a recommendation only. It never silently moves,
links, stages, commits or publishes the file. The user approves the chosen
`collect`, registration, local-only or ordinary product-Git action. When unsure,
the safe result is `unclassified`, not a public commit.

Example rubric:

- `PROJECT_SPEC.md`: public released requirements -> `project-git`; unpublished
  requirements -> `devkit-git`.
- `SECURITY.md`/`PRIVACY.md`: public controls/policy -> `project-git`; sensitive
  internal controls/data flows -> `devkit-git`.
- `ENV.md`: public names/placeholders -> `project-git`; local values or secret
  material -> `blocked`, not a private commit.
- `ACCOUNT_MANAGER.md`: public account lifecycle -> `project-git`; sensitive
  credential/auth architecture -> `devkit-git`; real credentials -> `blocked`.
- `DATABASE_SCHEMA.md`, `OBSERVABILITY.md`, `DASHBOARD_SPEC.md`: public consumer
  contracts -> `project-git`; internal schema, endpoints, alerts or data sources
  -> `devkit-git`.
- `STRUCTURE.md` and `CONFIGURATION.md`: public layout/options -> `project-git`;
  private layout, local paths or machine settings -> `devkit-git` or
  `local-only` as appropriate.
- `DEVELOPMENT.md` and `TESTING.md`: public contributor commands -> `project-git`;
  private infrastructure or development-only workflow -> `devkit-git`.

Changes to the separate `project-docs-manager` repository are outside this
engine phase and require that repository owner's separate approval; this plan
changes only DevKit runtime guidance and inventory behavior.

### Implementation commit boundaries

Plan 005 itself remains uncommitted. A separate documentation-only commit for
the plan requires explicit owner approval and must not be combined with engine
implementation.

Each implementation phase is committed separately with a phase-specific subject,
full-suite evidence and a path-limited file set. Before every commit, inspect
the staged names and diff, and exclude this plan, the unrelated architecture
note and the pre-existing core-maintainer permission change. Do not use a broad
commit that could include them.

Phase 1, approved and in progress:

- Subject: `feat(inventory): add unified private-data inventory`.
- Manifest schema migration and unified inventory scan/list/status/verify.
- Init and existing private-collect integration without breaking
  collect/verify/prune/restore compatibility.
- Inventory agent routing, user documentation and regression tests.
- No registration, sync/reset, submodule alignment or tool-template behavior in
  this commit.
- Run the affected suites while iterating and the full suite before commit,
  with `Tests:` and `Verification:` evidence. No push, tag or version change.

Later phases require their own explicit approval and separate commits.

### Agent-format compatibility

No universal agent translator is included. Continue to maintain explicit
`AGENT.md` and `AGENT.openclaude.md` variants for sync guidance and keep user
agents tool-scoped. A new tool requires its registry entry, definition variant,
config adapter and discovery tests. A universal `agent.json` renderer or
behavioral compatibility layer would require a separate owner-approved design.

### Core-maintainer and documentation contract

Update `.opencode/agents/core-maintainer.md`, CLI help, architecture, commands,
configuration, getting-started, troubleshooting, changelog and the plan index as
part of the relevant phases. Review the pre-existing uncommitted
core-maintainer permission change with the owner before editing that file; never
overwrite it accidentally. Update `templates/skills/catalog.json` only if a
separate skill change is actually introduced, not merely because sync is added.

## Document change record

| Date | Editor | Provider / model id | Change | Original lines | New lines |
|---|---|---|---|---|---|
| 2026-12-20 | DeepSeek V4.1 Flash 1214 Free | `opencode` / `deepseek-v4.1-flash-free` | Added the Phase 5 implementation specification | Inserted after original line 906 | New lines 907-1010; original `## 12` shifted from 907 to 1012 (+105) |
| 2026-12-20 | DeepSeek V4.1 Flash 1214 Free | `opencode` / `deepseek-v4.1-flash-free` | Added consolidated phase implementation specifications for Phases 1-3 and 6-10 | Inserted after Phase 5 spec (new line 1010), before `## 12` | New lines 1012-1363; cumulative shift +458; original `## 12` now line 1365; original final line 1282 now line 1740 |
| 2026-12-27 | GLM-5.3-Flash (DevKit core maintainer session) | `opencode` / `z-ai/glm-5.3-flash` | Marked Phase 9 as implemented in commit `1f6d1ec` on `feat/sync-branch` after owner-approved implementation and full-suite evidence | Replaced heading and status at lines 1362-1365 | Heading now line 1362; status lines 1364-1367; subsequent content shifted +3 |
| 2026-12-27 | GLM-5.3-Flash (DevKit core maintainer session) | `opencode` / `z-ai/glm-5.3-flash` | Added the Phase 10 draft specification (rebase and history rewriting) as a proposed, unapproved draft for the required owner safety review; no engine behavior changed | Inserted after the Phase 10 blocked entry (old line 1418), before `## 12` | New lines 1420-1508; `## 12` shifted from 1420 to 1510 (+90 with the Phase 9 row) |
| 2026-12-28 | GLM-5.3-Flash (DevKit core maintainer session) | `opencode` / `z-ai/glm-5.3-flash` | Marked Phase 10 as implemented in commit `10b9a62` on `feat/sync-branch` after owner approval of the draft specification; recorded the two implemented adaptations (DEVKIT_UNATTENDED marker instead of stdin detection; all-or-nothing rollback including metadata failure; reword deferred) | Replaced heading and status at lines 1408-1411; added implementation records inside the draft specification | Heading now line 1408; status lines 1410-1417; subsequent content shifted +7 plus two records (+4, +7) |

Original lines 1-906 are unchanged. The Phase 5 specification remains at new
lines 907-1010. The consolidated section starts at new line 1012
(`### Consolidated phase implementation specifications`) and ends at new line
1363. Original `## 12` (originally line 907) is now line 1365, and original
line 1282 is now line 1740. This record was appended after the shifted original
content and replaces the earlier single-edit record; no other content was
changed.
