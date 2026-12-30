# Changelog

## Unreleased

- The engine now preinstalls exactly one agent: `project-devkit`, the default
  DevKit steward. The `project-coder`, `researcher`, `backup-coder` and
  `documentation-manager` templates were removed (issue #1). `devkit setup`
  regenerates `.devkit/generated/agents/` with only the shipped agent,
  `validate` requires only `project-devkit` as the generated OpenCode agent,
  and projects that want more agents add them under `.devkit/profile/agents/`.
- `devkit doctor` warns when `CONTEXT.md` sits directly under
  `.devkit/private/` and `instructions.context` does not reference it, and
  prints the steps to adopt the file as the project context or remove it. The
  engine never moves or deletes private data itself.
- Catalog skills can track stable release tags. A catalog entry with
  `"release": "latest-stable"` resolves the highest stable SemVer tag
  (prereleases excluded) from the skill source at install time, records the
  resolved tag and commit in `skills/lock.json`, and falls back to the entry's
  pinned commit SHA when the source has no stable release tag. `setup`
  upgrades mandatory release-tracked skills when a newer stable tag exists and
  `devkit skills add` re-resolves them; an unreachable source keeps the
  installed content and reports a warning. Entries without `release` keep
  exact SHA pinning.

## 0.4.0-alpha.1

- Prerelease packages now use SemVer 2.0.0 identifiers, starting with
  `0.4.0-alpha.1`. `devkit update` compares versions by SemVer precedence:
  numeric prerelease identifiers compare numerically, other identifiers compare
  lexically, a release is newer than its prereleases, and `+build` metadata is
  ignored.
- DevKit now ships as a ROMS runtime package. `src/Core/Build-Package.ps1`
  builds `build/devkit-<version>.rms` with `runtime.json` and
  `roms_package.json`, and verifies that the package contains exactly the
  payload plus both manifests.
- Added `system` and `portable` engine modes. `system` is the default and uses
  the installed runtime at `C:\roms\devkit` or `DEVKIT_RUNTIME_ROOT`;
  `portable` copies the payload and `runtime.json` into `.devkit/engine`. A
  portable engine serves only its owner project or a subdirectory of it.
- Added role detection for a core checkout and a runtime. A core checkout
  refuses runtime commands and keeps only the core build scripts.
- Replaced the config schema with schema 2. `engine.mode` is `system` or
  `portable`; `engine.version` is recorded at `init` or `update`. Schema 1 is
  rejected without migration.
- Added `devkit update` for portable projects. It stages the system runtime in
  `.devkit/engine.new`, activates it, runs the new engine's setup, and restores
  the previous engine and config version if setup fails. A same-version source
  is a no-op; an older source needs `-Force`.
- Added `devkit skills` with `list`, `add`, `remove` and `status`. Skills
  install from Git sources pinned to full 40-character commit SHAs, live in
  `.devkit/skills/<id>/`, and are recorded in `skills/lock.json`. The lock hash
  ignores user-managed extension data.
- Reworked `devkit private collect` to move accepted data into
  `.devkit/private`, then link the original path back. A file becomes a file
  link; a directory becomes one entry-folder junction. The operation stages the
  copy, verifies SHA-256 hashes, adds the local exclude, rolls back on failure
  and enforces 100 MiB per file and 500 MiB per operation unless `-Force` is
  given.
- The private manifest is schema 2 and records `kind`, `linkType`, size and
  status. `prune` and `restore` require `-Approve`; `verify` and `list` remain
  read-only. A schema 1 manifest is read and rewritten as schema 2.
- `report send` still writes a local report first. The default remote target is
  the packaged `devkit-core` issue URL; with `-Approve`, a default target, a
  valid `reportRepo` and an authenticated `gh`, it posts with
  `gh issue create` and prints the issue URL. An overridden target, a missing
  `gh` or a failed call prepares a sanitized `.issue.md` body instead.
- Both DevKit agents remain primary, never subagents. `project-devkit` applies
  `git.mode` to `devkit update` and `devkit skills`; `-Approve` stays scoped to
  `private`, `report send remote` and the Git gateway. Its templates use the
  installed `devkit` command for a system project, the portable
  `.devkit/engine/devkit.ps1` otherwise, and the gateway forms `devkit git` or
  `.devkit/engine/devkit-git.ps1`. The runtime `help` output uses the same forms
  and locates `devkit-git.ps1` in the runtime or the portable engine.
- Mapped the exit-code table across commands. `validate` uses `2` for a
  validation failure; commands that require Git exit `5` when Git is missing; a
  missing approval (`report send` and private `prune`/`restore`) exits `3`;
  safety and policy refusals exit `4`; usage, config and environment errors
  remain `1`.
- Stopped writing Git identities. DevKit never sets or inspects `user.name`,
  `user.email` or any signing or GPG value in any repository config, global or
  local. The previous local `DevKit Agent` fallback in the project `.devkit`
  repository and the coordinated-commit identity pre-check are removed; Git
  uses your normal Git configuration, and when no identity is configured Git
  fails the commit with its own error and no commits are created.
- Updated all documentation and examples for the runtime package, schema 2,
  engine modes, skills, private move-and-link and default reports.
- Split the test suite into selectable `Static`, `Package`, `Core`, `Schema`,
  `Git`, `Private`, `Sync`, `Reports`, `Folders` and `Workspace` suites. `Static`
  covers help, agent templates, documentation and examples; `All` remains the
  default and runs every suite.
- Split always-loaded agent context from task procedures. The generated
  `AGENTS.md` and both `project-devkit` prompts keep universal rules,
  permissions, boundaries and a task router. Engine agents live in canonical
  `templates/agents/<agent>/` folders with `AGENT.md` for OpenCode,
  `AGENT.openclaude.md` for OpenClaude, and one task-context file per task area.
  Git, private-data, inventory, sync, report and setup procedures are generated
  under `.devkit/generated/agents/project-devkit/` and loaded only when needed.
  `setup` rebuilds the tree, removes the legacy `generated/agent-context/` tree,
  `validate` rejects a missing or stale file, and the `Static` suite enforces
  prompt size and router completeness.
- Added the packaged `templates/tools.json` source registry. Init, setup and
  validation resolve the same tool list, with explicit `tools.<id>` config
  values overriding registry defaults and enabled unknown IDs rejected. Setup
  now generates `.devkit/generated/tools/<id>/`, one canonical
  `.devkit/generated/skills/` tree and output-only
  `.devkit/generated/tools.json`; the generated registry never drives
  generation. Tool roots retarget to the new folders, stale generated folders
  and disabled managed links are cleaned without deleting real user folders,
  and shared-skills copy fallbacks are validated by whole-tree content hashes.
- Added staged migration for existing real tool folders. `setup -DryRun`
  reports the migration and plain `setup` refuses it with the exact `-Force`
  command. Approved migration backs up the original, classifies managed and
  byte-identical content, preserves effective config and arbitrary user entries
  in local-only `.devkit/profile/tools/<id>/`, validates a temporary root link,
  and restores the original on failure. Overlay agents stay tool-scoped;
  enabled overlay skills join the shared tree with identical-duplicate
  collapsing and conflict refusal. `/profile/tools/` is required to be ignored
  and is never staged or committed by setup.
- Added tracked tool templates in `.devkit/profile/tool-templates/<tool-id>/`.
  Teams author and commit shared per-tool defaults in the project DevKit
  repository; DevKit never creates, modifies, deletes or commits template
  files, and `init` creates no template directory. Setup layers each tool from
  engine defaults, then the tracked template, then the ignored local overlay:
  non-permission config properties override earlier layers, the `permissions`
  array comes from the most specific layer that supplies one, missing engine
  and private-data rules are appended with exact-duplicate collapsing and
  `default_agent` stays `project-devkit`; copy-adapter configs are copied
  verbatim (local overlay, then template, then engine). Template agents and
  arbitrary entries are additive with byte-identical collapsing, and different
  content for an existing ID stops setup with exit `4`. Every setup (including
  `-DryRun`), `validate` and portable `update` validate all template trees
  first, refusing unknown tool IDs, absolute or `..` paths, links that escape
  the project or target reserved managed paths, secret-like names or content,
  and a template `skills` directory. Tracked templates are restored with the
  private history by approved sync reset, while `-PreserveLocal` keeps the
  ignored overlays; uncommitted tracked template changes stop coordinated
  operations through the clean-worktree preflight.
- Added the unified private-data inventory in `.devkit/private/manifest.json`
  schema 3. Init creates the manifest, setup refreshes it, and `devkit inventory
  scan|list|status|verify` inventories ordinary private inputs, local-only files,
  generated/runtime artifacts, development documents and link targets without
  following external datasets or reading secret values. Existing collected
  lifecycle entries and schemas 1-2 migrate without data loss, and a new
  on-demand `project-devkit/inventory.md` procedure teaches content-review and
  tracking recommendations (`project-git`, `devkit-git`, `local-only`, `blocked`
  and `unclassified`).
- Added explicit inventory registration. `devkit inventory register` classifies
  arbitrary files as `devkit-tracked`, `devkit-ignored`, `product-excluded` or
  `external-link` without silently collecting, staging or publishing content.
  Registration can add local ignore/exclude rules, refuses secret containers,
  unsafe paths and product-tracked candidates, preserves external-link
  classification across scans, and requires a separate approved private commit
  for `devkit-tracked` sources.
- Added `devkit sync -SyncAction status|adopt` for read-only workspace inspection
  and approved current-state adoption. Status reports product, configured child
  and private HEADs, branches, staged/unstaged state, real Git-dir operation
  markers, submodule pins, checkpoint ID, inventory digest and live inventory
  differences. Non-paired adoption requires `-Approve` and appends schema 1
  checkpoints to `refs/devkit-sync/state` without creating product or private
  working-branch commits, moving pins or rewriting history. Isolated alternate-
  index staging preserves user files, compare-and-swap updates protect metadata
  parentage, and dirty trees, in-progress operations, ambiguous identities,
  unresolved HEADs and pin drift refuse unsafe adoption. Added the `Sync` suite
  and on-demand OpenCode/OpenClaude sync procedure.
- Added approved scoped `devkit sync -SyncAction reset|uncommit` with explicit
  `-Scope product|devkit|workspace`, full 40-character `-To`, `-Approve` and
  `-PreserveLocal` gates. Missing approval or local preservation prints the
  validated plan (action, scope, target, affected branches and HEAD changes,
  snapshot coverage without local values) and exits `3` before any write.
  Reset hard-resets only the scoped repositories, restores local overlays,
  config, audit log and mount or collected-source link definitions without
  following external datasets, then runs setup without repeating real-folder
  tool migration, inventory verify and validation before appending
  `operation=reset` metadata and reporting `paired`. Uncommit soft-resets the
  scoped repositories, leaves former committed changes staged and reports
  `dirty`. Workspace targets are local schema 1 metadata checkpoints validated
  for complete mappings, branches, child commits and root gitlinks before
  ancestry; absent, pre-adoption, incomplete and mismatched targets refuse
  distinctly. Product-only reset refuses to strand a submodule pin. An
  exclusive lock revalidates HEADs, mappings and metadata before mutation.
  Failures after mutation restore only changed or touched repositories with
  expected-old checks, restore local content, revert metadata with
  compare-and-swap, retain the backup and report affected repositories and
  failed steps when rollback is incomplete. Added `Sync` tests for gates and
  plans, both scopes, workspace checkpoints, submodule pins, snapshot links,
  refusals, rollback and concurrency.
- Added approved selective `devkit sync -SyncAction commit -Message <message>`
  with staged-only repository selection, a shared message and `-Approve`. The
  read-only plan prints affected repositories, branches, HEADs, staged tree ids,
  metadata intent and expected state; missing approval exits `3`. Product,
  child-only, private and coordinated product-plus-private commits use
  `git commit-tree` without executing hooks or signing programs, keep the
  message out of metadata and never move submodule pins. Preflight refuses
  missing or empty staged changes, unstaged affected changes, staged child
  gitlinks, missing checkpoints, in-progress operations, detached or unresolved
  branches, duplicate IDs and existing pin drift. DevKit never inspects Git
  identity; when none is configured, Git fails object creation with its own
  error. A lock revalidates metadata, HEADs, branches, mappings, pins and staged trees;
  setup without tool migration, inventory verification and validation run
  before commit creation. Metadata records `operation=commit`, empty `scope`
  and `target`, and a `commits` array. Ref updates use expected-old checks in
  child, product, private order; failures restore refs, saved indexes, tracked
  content and metadata with compare-and-swap, retain index backups under
  `.devkit/backups/sync-commit-<id>/` when incomplete and report exact partial
  state. Added `-NoToolMigration` to `devkit setup` to skip real tool-folder
  migration without refusing and leave real folders untouched.
- Added approved local branch creation and switching through
  `devkit sync -SyncAction branch -BranchAction create|switch -Name <branch>
  -Scope product|devkit|workspace [-From <commit>] -Approve`. Missing approval
  prints the read-only plan and exits `3`. Names must not start with `-` and must
  pass `git check-ref-format --branch`. `create` uses `git update-ref` with an
  expected zero old value against HEAD or a full 40-character local `-From`
  commit id, changes no branch, index or worktree and writes no metadata.
  `switch` requires local branches, sets HEAD and tree without hooks or project
  binaries, and appends `operation=branch`, scope and target metadata. Workspace
  scope orders configured children, product, then `.devkit`. Preflight refuses
  dirty worktrees, in-progress operations, detached or unresolved HEADs,
  duplicate IDs, pin drift, wrong branch existence and invalid names with exit
  `4`; mutation failures restore prior symbolic refs and trees in reverse order,
  leave metadata unchanged and report exact partial state. No branch deletion,
  remote-tracking creation, push, tag or pin movement. Scoped Git invocations
  now set `GIT_OPTIONAL_LOCKS=0` and sync reads staged and unstaged state
  through `git status --porcelain` instead of `git diff`, so read-only sync
  work never refreshes or rewrites a repository index.
- Added approved coordinated merge and cherry-pick through
  `devkit sync -SyncAction merge|cherry-pick -Scope product|devkit|workspace
  -ProductCommit <sha> -DevkitCommit <sha> [-ChildCommit <id>=<sha>] -Approve`.
  Scope must match the repositories recorded by the latest checkpoint linkage
  (`commits` from a commit checkpoint, `affected` from a merge/cherry-pick
  checkpoint); missing, ambiguous or mismatched linkage refuses with exit `4`.
  Every source must be a full 40-character local commit that resolves exactly
  and is an ancestor of the repository HEAD or reachable from a local branch or
  tag; missing, dangling and remote-only sources refuse. Affected repositories
  are applied in configured-child, product, private order with hooks, signing,
  prompts and editors disabled, and worktree writes honor the repository's
  configured `core.autocrlf` like the user's own Git (a forced
  `core.autocrlf=false` merge would read a configured-CRLF worktree as locally
  modified and could flip worktree line endings during rollback). Any conflict
  stops everything: in-progress
  operations are aborted in every touched repository and every affected ref,
  saved index and tracked worktree is restored in reverse order with
  expected-value checks; nothing is auto-resolved and no side is left committed
  while another is conflicted. Only after every affected operation succeeds does
  DevKit append `operation=merge` or `operation=cherry-pick` metadata with the
  scope, ordered target and an `affected` array, verify `paired` or `pin-drift`
  and remove transient state. An incomplete rollback names each repository's
  ref/index/worktree/verification state, the metadata state and the retained
  backup under `.devkit/backups/sync-merge-<id>/` (or `sync-cherry-pick-<id>/`)
  with `rollback.txt`. No rebase, remote contact, pin movement, history rewrite
  or automatic conflict resolution; a later `sync continue` workflow remains
  separate and unimplemented.
- Added approved coordinated fetch, pull and push through
  `devkit sync -SyncAction fetch|pull|push -Scope product|devkit|workspace`
  with explicit remotes (`-Remote`; workspace uses `-ProductRemote`,
  `-DevkitRemote` and `-ChildRemote <id>=<name>`), required `-Branch` for
  pull/push, redacted URL display and refusal of credential-bearing,
  control-character or disallowed-transport URLs without echoing secrets.
  `fetch` updates remote-tracking refs only, reports drift and never merges.
  `pull` fetches then applies the approved checkpoint-linked merge under the
  operation lock, recording `operation=merge` metadata only after all merges
  succeed. `push` requires paired state, dry-runs every ref to refuse force,
  then publishes affected children, product, private branch and finally
  `refs/devkit-sync/state`, verifying each ref with `ls-remote`. Partial
  publication reports succeeded, failed and unattempted refs with recovery
  steps; remote updates are never rolled back. Help, docs, agent context and
  the `Sync` suite cover local bare remotes, drift, push order, partial
  failure, redaction, no implicit merge, no force and PowerShell 5.1.
- Added approved history rewriting through
  `devkit sync -SyncAction rebase -Scope product|devkit|workspace
  -RebaseOnto <branch-or-commit> -ConfirmHistoryRewrite -Approve`. The plan
  reports the per-repository replay range and commit count and is
  revalidated under the operation lock; a count mismatch aborts before any
  ref moves. Backup refs `refs/devkit-sync/backup/rebase-<operation>/<repoId>`
  pin each original head, and a conflict or any later failure - including a
  metadata update failure - aborts the interrupted rebase and rolls every
  touched repository back with the checkpoint unchanged, retaining backup
  refs with recovery steps. Only after every repository verifies clean and
  the new `operation=rebase` checkpoint is written and `paired` (or
  `pin-drift`) are the backup refs removed. Rebase refuses unattended
  contexts (`DEVKIT_UNATTENDED`) before planning, never contacts remotes,
  publishes or force-pushes, and publishing rewritten history remains a
  separate owner-approved operation. Help, docs, agent context and the
  `Sync` suite cover the approval gates, clean and workspace rebases,
  conflict rollback, metadata-failure rollback, backup-ref retention and
  PowerShell 5.1.

## 0.3.0

- Added the private-data engine: `devkit.ps1 private` with `collect`, `verify`,
  `prune`, `restore` and `list`.
- `collect` refuses tracked, dirty and known secret files, copies through a
  staging directory, verifies SHA-256 hashes, writes
  `.devkit/private/manifest.json` and commits through the gateway. It never
  deletes the original.
- `prune` requires `-Approve`, re-verifies the committed copy and source hash,
  and deletes the source only after Git records the copy. `restore` is the
  reverse path.
- Added `report send` with `local` and `remote` targets. A local send copies the
  report to `maintainer.reportTarget` or `<maintainer.coreRepository>/reports/inbox`
  and verifies the SHA-256 hash. A remote send prepares a sanitized `.issue.md`
  body and prints the URL without posting.
- Added `maintainer.reportRemote` for the optional `devkit-core` issue URL.
- Added `report list` and `-ReportAction` to the `report` command.
- The bootstrap installer records its source in `.devkit-core-source`, and
  `init` uses that marker when `maintainer.coreRepository` is empty.
- The `project-devkit` agent now denies every shell command except the DevKit
  CLI and the Git gateway.
- Added private-manifest validation to `validate`.
- Updated documentation for private data, report sending and the shell boundary.

## 0.2.0

- Added a mandatory project DevKit Git repository at `.devkit/` for every
  project, including plain folders.
- Added `.devkit/.gitignore`, an optional initial commit and parent-project
  excludes for the whole `/.devkit` directory.
- Added the scoped `devkit-git.ps1` gateway and `devkit.ps1 git` command with
  `manual`, `ask` and `auto` modes, approval gating, audit logging and
  sanitized capability reports.
- Added the `project-devkit` default agent for DevKit repository maintenance,
  private-data collection and reports.
- Added `maintainer.coreRepository` and `maintainer.reportTarget`, recorded at
  init time.
- Added the `devkit.ps1 report` command with strict token and numeric-count
  sanitization.
- Added the `devkit-core` maintainer agent and `.opencode` configuration.
- Extended `validate` and `doctor` with DevKit repository, `.gitignore` and
  tracked-ignored-path checks.
- Updated documentation for the Git gateway, approval exit codes, reports,
  private-data collection and the new default agent.

## 0.1.0

- Initial universal engine.
- Project-local `.devkit/` config with vendored engine by default.
- `init`, `setup`, `validate`, `doctor` and `version` commands.
- Plain and multi-repository workspace support.
- Live links to external files and folders, plus in-place managed folders,
  through the `folders` config section.
- Private docs, dataset mounts and secret references.
- Generated `AGENTS.md`, OpenCode and OpenClaude configuration.
- Windows PowerShell 5.1 and PowerShell 7+ compatibility, including native Git calls in plain folders.
- Disposable integration tests.
