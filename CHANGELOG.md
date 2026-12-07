# Changelog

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
